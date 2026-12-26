"""Generate review candidates and adopt explicitly into a Godot project."""

import argparse
import hashlib
import json
import re
import struct
import subprocess
import time
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

from PIL import Image

from .tasks import queue_path

BLENDER = """
import bpy, sys
source, dest = sys.argv[-2:]
bpy.ops.wm.read_factory_settings(use_empty=True)
ext = source.lower().split('.')[-1]
if ext == 'obj':
    bpy.ops.wm.obj_import(filepath=source)
elif ext == 'fbx':
    bpy.ops.import_scene.fbx(filepath=source)
else:
    bpy.ops.import_scene.gltf(filepath=source)
if not any(o.type=='MESH' and len(o.data.polygons) for o in bpy.context.scene.objects):
    raise RuntimeError('No mesh faces')
bpy.ops.export_scene.gltf(export_format='GLB', filepath=dest)
"""


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1048576), b""):
            h.update(chunk)
    return h.hexdigest()


def validate(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Missing or linked output")
    if path.suffix == ".png":
        with Image.open(path, formats=["PNG"]) as im:
            im.verify()
        with Image.open(path) as im:
            im.load()
            return {"size": im.size}
    with path.open("rb") as f:
        header = f.read(20)
        if len(header) != 20:
            raise ValueError("Incomplete GLB")
        magic, version, size, length, kind = struct.unpack("<4sIII4s", header)
        if (magic, version, size, kind) != (
            b"glTF",
            2,
            path.stat().st_size,
            b"JSON",
        ) or length > min(size - 20, 32 << 20):
            raise ValueError("Invalid GLB header")
        doc = json.loads(f.read(length))
        if not doc.get("meshes") or any(
            "uri" in entry for key in ("buffers", "images") for entry in doc.get(key, [])
        ):
            raise ValueError("Expected self-contained GLB with meshes")
        return {"meshes": len(doc["meshes"])}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def comfy(workflow, node, port, timeout):
    client = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    deadline = time.monotonic() + timeout

    def request(endpoint, body=None):
        left = deadline - time.monotonic()
        if left <= 0:
            raise TimeoutError("ComfyUI timeout")
        req = urllib.request.Request(
            f"http://127.0.0.1:{port}/" + endpoint,
            data=json.dumps(body).encode() if body else None,
            headers={"Content-Type": "application/json"},
        )
        with client.open(req, timeout=min(30, left)) as r:
            data = r.read((64 << 20) + 1)
            if len(data) > 64 << 20:
                raise ValueError("ComfyUI output exceeds 64 MiB")
            return data

    ticket = json.loads(request("prompt", {"prompt": workflow}))["prompt_id"]
    while True:
        job = json.loads(request("history/" + urllib.parse.quote(ticket, safe=""))).get(ticket)
        if job:
            if job.get("status", {}).get("status_str") == "error":
                raise ValueError("ComfyUI workflow failed")
            item = job["outputs"][node]["images"][0]
            if item.get("type") != "output":
                raise ValueError("Choose a SaveImage output")
            return request(
                "view?"
                + urllib.parse.urlencode({k: item[k] for k in ("filename", "subfolder", "type")})
            ), ticket
        time.sleep(0.5)


def adopt(root, folder, dest):
    if folder.resolve() != folder:
        raise ValueError("Linked candidate")
    meta = json.loads((folder / "manifest.json").read_text())
    suffix = {"comfy": ".png", "blender": ".glb", "runner": ".glb"}[meta["provider"]]
    source = folder / ("candidate" + suffix)
    validate(source)
    if not meta["license"].strip() or digest(source) != meta["sha256"]:
        raise ValueError("Candidate changed or missing license")
    target = (root / dest).resolve()
    if (
        root not in target.parents
        or target.suffix != suffix
        or any(part.startswith(".") for part in target.relative_to(root).parts)
    ):
        raise ValueError("Expected a visible project path with matching extension")
    target.parent.mkdir(parents=True, exist_ok=True)
    receipt = target.with_name(target.name + ".provenance.json")
    with receipt.open("x", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    try:
        with target.open("xb") as out:
            try:
                with source.open("rb") as src:
                    while chunk := src.read(1048576):
                        out.write(chunk)
                out.flush()
                if digest(target) != meta["sha256"]:
                    raise ValueError("Copy verification failed")
            except BaseException:
                out.close()
                target.unlink()
                raise
    except BaseException:
        receipt.unlink()
        raise
    return {"adopted": target.relative_to(root).as_posix()}


def stage(root, base, a):
    src = a.input.resolve(strict=True)
    if not a.license.strip() or not 1 <= a.timeout <= 86400:
        raise ValueError("Provide a license and a timeout from 1 to 86400 seconds")
    folder = base / uuid.uuid4().hex
    folder.mkdir(parents=True)
    out = folder / ("candidate.png" if a.action == "comfy" else "candidate.glb")
    meta = {
        "provider": a.action,
        "license": a.license,
        "input": src.name,
        "input_sha256": digest(src),
        "id": folder.name,
    }
    if a.action == "comfy":
        data, ticket = comfy(
            json.loads(src.read_text(encoding="utf-8-sig")), a.node, a.port, a.timeout
        )
        meta.update(prompt_id=ticket, node=a.node)
        out.write_bytes(data)
    else:
        if a.action == "blender":
            if src.suffix.lower() not in {".obj", ".fbx", ".glb", ".gltf"}:
                raise ValueError("Unsupported Blender input")
            script = folder / "convert.py"
            script.write_text(BLENDER)
            cmd = [
                a.blender,
                "--background",
                "--factory-startup",
                "--disable-autoexec",
                "--python-exit-code",
                "1",
                "--python",
                str(script),
                "--",
                str(src),
                str(out),
            ]
        else:
            if root in a.config.resolve().parents:
                raise ValueError("Runner configuration must be outside project")
            config = json.loads(a.config.read_text(encoding="utf-8-sig"))
            cmd = config["argv"]
            if (
                not isinstance(cmd, list)
                or not all(isinstance(s, str) and s for s in cmd)
                or not cmd
                or not {"{input}", "{output}"}.issubset(cmd[1:])
            ):
                raise ValueError("Runner needs separate {input} and {output} arguments")
            meta.update(model=config["model"], config_sha256=digest(a.config))
            cmd = [{"{input}": str(src), "{output}": str(out)}.get(s, s) for s in cmd]
        with (folder / "run.log").open("wb") as log:
            subprocess.run(
                cmd, cwd=folder, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=a.timeout
            )
    meta.update(validate(out), sha256=digest(out))
    (folder / "manifest.json").write_text(json.dumps(meta, indent=2))
    return dict(meta, preview=str(out))


def main(argv=None):
    p = argparse.ArgumentParser(prog="dcc-mcp-godot asset")
    p.add_argument("--project", type=Path, required=True)
    sub = p.add_subparsers(dest="action", required=True)
    for name in ("blender", "comfy", "runner"):
        s = sub.add_parser(name)
        s.add_argument("--input", type=Path, required=True)
        s.add_argument("--license", required=True)
        s.add_argument("--timeout", type=int, default=900)
        if name == "blender":
            s.add_argument("--blender", default="blender")
        elif name == "runner":
            s.add_argument("--config", type=Path, required=True)
        else:
            s.add_argument("--port", type=int, default=8188)
            s.add_argument("--node", required=True)
    s = sub.add_parser("adopt")
    s.add_argument("id", type=str)
    s.add_argument("--dest", type=Path, required=True)
    a = p.parse_args(argv)
    try:
        root = a.project.resolve()
        base = queue_path(root).parent / "candidates"
        if base.resolve() != base:
            raise ValueError("Linked candidate directory")
        if a.action == "adopt":
            if not re.fullmatch("[0-9a-f]{32}", a.id):
                raise ValueError("Invalid candidate id")
            result = adopt(root, base / a.id, a.dest)
        else:
            result = stage(root, base, a)
        print(json.dumps(result))
        return 0
    except (
        OSError,
        ValueError,
        TypeError,
        KeyError,
        IndexError,
        AttributeError,
        subprocess.SubprocessError,
    ) as e:
        print(json.dumps({"error": str(e)}))
        return 2

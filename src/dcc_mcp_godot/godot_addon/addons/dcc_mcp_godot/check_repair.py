"""Mend one 3D model inside a hidden Blender. Started by check_repair.gd.

Reads the model and a list of operations, writes another file and never touches
the original. Two small pictures and the distance between both shapes show what
the repair changed.
"""

import json
import math
import sys
import traceback
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

SAMPLES = 4000
PICTURE = 420
# The same limits as check_mesh.gd, which counts the holes.
OPEN_SHARE = 0.12
HOLE_SIZE = 0.35


def meshes():
    return [
        item for item in bpy.context.scene.objects if item.type == "MESH" and item.data.polygons
    ]


def triangles():
    return sum(len(polygon.vertices) - 2 for item in meshes() for polygon in item.data.polygons)


def open_model(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    kind = path.suffix.lower()
    if kind in {".glb", ".gltf"}:
        bpy.ops.import_scene.gltf(filepath=str(path))
    elif kind == ".obj":
        bpy.ops.wm.obj_import(filepath=str(path))
    elif kind == ".blend":
        bpy.ops.wm.open_mainfile(filepath=str(path))
    elif kind == ".fbx":
        if hasattr(bpy.ops.wm, "fbx_import"):
            bpy.ops.wm.fbx_import(filepath=str(path))
        else:
            bpy.ops.import_scene.fbx(filepath=str(path))
    else:
        raise ValueError(f"Blender cannot open {kind} files here")
    # Bones drawn with a custom shape bring a mesh that is not part of the model.
    shapes = {
        bone.custom_shape
        for item in bpy.context.scene.objects
        if item.type == "ARMATURE"
        for bone in item.pose.bones
        if bone.custom_shape
    }
    for shape in shapes:
        bpy.data.objects.remove(shape)
    if not meshes():
        raise ValueError("There is no surface in this model")


def bounds():
    corners = [item.matrix_world @ Vector(corner) for item in meshes() for corner in item.bound_box]
    low = Vector(min(corner[axis] for corner in corners) for axis in range(3))
    high = Vector(max(corner[axis] for corner in corners) for axis in range(3))
    return low, high


def surface():
    """Every triangle of the scene, in world space."""
    points, faces = [], []
    for item in meshes():
        first = len(points)
        points.extend(item.matrix_world @ vertex.co for vertex in item.data.vertices)
        faces.extend([first + index for index in face.vertices] for face in item.data.polygons)
    return points, faces


def distance(before, after, size):
    """Largest and mean gap between two surfaces, as a percentage of the size."""
    gaps = []
    for (points, _faces), other in ((before, after), (after, before)):
        tree = BVHTree.FromPolygons(*other)
        for point in points[:: max(1, len(points) // SAMPLES)]:
            hit = tree.find_nearest(point)
            if hit[3] is not None:
                gaps.append(hit[3])
    if not gaps or size <= 0:
        return {"largest": 0.0, "average": 0.0}
    return {
        "largest": round(100 * max(gaps) / size, 3),
        "average": round(100 * sum(gaps) / len(gaps) / size, 4),
    }


def split_bad_edges(shape):
    """Edges shared by three faces or more block the simplification."""
    for _ in range(3):
        bad = [edge for edge in shape.edges if len(edge.link_faces) > 2]
        if not bad:
            return
        bmesh.ops.split_edges(shape, edges=bad)


def lines_of(edges):
    """Edges that touch each other, line by line."""
    left, found = set(edges), []
    while left:
        waiting, line = [left.pop()], []
        while waiting:
            current = waiting.pop()
            line.append(current)
            for vertex in current.verts:
                for other in vertex.link_edges:
                    if other in left:
                        left.remove(other)
                        waiting.append(other)
        found.append(line)
    return found


def width(elements):
    """The diagonal of the box around these faces or edges."""
    points = [vertex.co for element in elements for vertex in element.verts]
    return math.sqrt(
        sum((max(p[a] for p in points) - min(p[a] for p in points)) ** 2 for a in range(3))
    )


def islands(shape):
    """Pieces that share no point, as check_mesh.gd counts them."""
    seen, found = set(), []
    for face in shape.faces:
        if face in seen:
            continue
        seen.add(face)
        open_faces, island = [face], []
        while open_faces:
            current = open_faces.pop()
            island.append(current)
            for vertex in current.verts:
                for other in vertex.link_faces:
                    if other not in seen:
                        seen.add(other)
                        open_faces.append(other)
        found.append(island)
    return found


def loops_of(line):
    """The closed loops of a line of edges, which may cross itself."""
    left, found = set(line), []
    while left:
        edge = left.pop()
        path = [edge.verts[0], edge.verts[1]]
        while path:
            last = path[-1]
            if last in path[:-1]:
                start = path.index(last)
                found.append(path[start:-1])
                path = path[: start + 1]
            following = next((other for other in path[-1].link_edges if other in left), None)
            if not following:
                break
            left.remove(following)
            path.append(following.other_vert(path[-1]))
    return [loop for loop in found if len(loop) > 2]


def close(shape, loop):
    """A face over this hole, that faces the same way as its neighbours."""
    edge = shape.edges.get((loop[0], loop[1]))
    near = edge.link_loops[0] if edge and edge.link_loops else None
    if near and near.vert == loop[0]:
        loop = loop[::-1]
    try:
        face = shape.faces.new(loop)
    except ValueError:  # The same points already hold a face.
        return None
    if near:
        face.material_index = near.face.material_index
        face.smooth = near.face.smooth
    for layer in shape.loops.layers.uv.values():
        for corner in face.loops:
            # Borrow the texture around the hole instead of its first pixel.
            side = next((o for o in corner.vert.link_loops if o.face != face), None)
            if side:
                corner[layer].uv = side[layer].uv
    return face


def fill_holes(shape):
    lines = []
    for piece in islands(shape):
        edges = {edge for face in piece for edge in face.edges}
        torn = [edge for edge in edges if edge.is_boundary]
        # An open piece, such as a leaf, is not a closed one with holes, and an
        # opening as wide as its piece was left on purpose.
        if torn and len(torn) < len(edges) * OPEN_SHARE:
            limit = width(piece) * HOLE_SIZE
            lines.extend(line for line in lines_of(torn) if width(line) < limit)
    # Without Blender's own operators, which read the whole model for each hole.
    made = [face for line in lines for loop in loops_of(line) if (face := close(shape, loop))]
    shape.normal_update()
    bmesh.ops.triangulate(shape, faces=[face for face in made if len(face.verts) > 3])
    return len(made)


def crumbs_of(shape, job):
    """Judged by size, not by triangles: a button or a pupil is no crumb."""
    pieces = islands(shape)
    whole = width(shape.faces) if shape.faces else 0
    crumbs = [piece for piece in pieces if width(piece) < whole * job["crumb_size"]]
    return crumbs if len(crumbs) < len(pieces) else []


def drop_crumbs(shape, job):
    crumbs = crumbs_of(shape, job)
    if not crumbs:
        return 0
    bmesh.ops.delete(shape, geom=[face for piece in crumbs for face in piece], context="FACES")
    return len(crumbs)


def clean(item, job, report):
    data = item.data
    size = max(item.dimensions.length, 1e-6) / max(max(abs(axis) for axis in item.scale), 1e-6)
    shape = bmesh.new()
    shape.from_mesh(data)
    points = len(shape.verts)
    bmesh.ops.remove_doubles(shape, verts=shape.verts, dist=size * 1e-5)
    bmesh.ops.dissolve_degenerate(shape, edges=shape.edges, dist=size * 1e-6)
    report["points_merged"] += points - len(shape.verts)
    if job["crumbs"]:
        report["crumbs_removed"] += drop_crumbs(shape, job)
    if job["holes"]:
        report["holes_filled"] += fill_holes(shape)
    if job["turn"]:
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    if job["triangles"]:
        whole = not crumbs_of(shape, job)
        split_bad_edges(shape)
        if whole:
            # The split sets tiny pieces free: they would eat the triangles of the rest.
            job["without_crumbs"].add(item)
            drop_crumbs(shape, job)
    shape.to_mesh(data)
    shape.free()
    data.update()


def simplify(item, ratio):
    modifier = item.modifiers.new("Simplify", "DECIMATE")
    modifier.ratio = ratio
    modifier.use_collapse_triangulate = True
    with bpy.context.temp_override(object=item, active_object=item, selected_objects=[item]):
        while item.modifiers[0] != modifier:
            bpy.ops.object.modifier_move_up(modifier=modifier.name)
        bpy.ops.object.modifier_apply(modifier=modifier.name)


def mend(item, job):
    """Remove the crumbs and the holes that the simplification has just made."""
    shape = bmesh.new()
    shape.from_mesh(item.data)
    if item in job["without_crumbs"]:
        drop_crumbs(shape, job)
    fill_holes(shape)
    shape.to_mesh(item.data)
    item.data.update()
    shape.free()


def base_shader(material):
    nodes = material.node_tree.nodes if material and material.node_tree else []
    return next((node for node in nodes if node.type == "BSDF_PRINCIPLED"), None)


def show_channel(item, channel):
    """Make the original glow with one of its channels, so that light is left out."""
    for slot in item.material_slots:
        shader = base_shader(slot.material)
        if shader is None:
            continue
        tree = slot.material.node_tree
        output = next(node for node in tree.nodes if node.type == "OUTPUT_MATERIAL")
        glow = tree.nodes.new("ShaderNodeEmission")
        if channel == "color":
            source = shader.inputs["Base Color"]
            if source.links:
                tree.links.new(source.links[0].from_socket, glow.inputs["Color"])
            else:
                glow.inputs["Color"].default_value = source.default_value
        else:
            mix = tree.nodes.new("ShaderNodeCombineColor")
            mix.inputs[0].default_value = 1.0
            for index, name in ((1, "Roughness"), (2, "Metallic")):
                source = shader.inputs[name]
                if source.links:
                    tree.links.new(source.links[0].from_socket, mix.inputs[index])
                else:
                    mix.inputs[index].default_value = source.default_value
            tree.links.new(mix.outputs[0], glow.inputs["Color"])
        tree.links.new(glow.outputs[0], output.inputs["Surface"])


def restore_shader(item):
    for slot in item.material_slots:
        shader = base_shader(slot.material)
        if shader:
            tree = slot.material.node_tree
            output = next(node for node in tree.nodes if node.type == "OUTPUT_MATERIAL")
            tree.links.new(shader.outputs[0], output.inputs["Surface"])


def copy_of(item):
    """The original surface, kept aside to paint the simplified one."""
    twin = item.copy()
    twin.data = item.data.copy()
    twin.modifiers.clear()
    twin.parent = None
    twin.matrix_world = item.matrix_world
    bpy.context.scene.collection.objects.link(twin)
    for slot in twin.material_slots:
        if slot.material:
            slot.material = slot.material.copy()
    twin.hide_render = True
    return twin


def repaint(item, original, side):
    """New UVs and textures, painted from the original with its relief."""
    scene = bpy.context.scene
    bpy.context.view_layer.objects.active = item
    for other in bpy.context.selected_objects:
        other.select_set(False)
    item.select_set(True)
    while item.data.uv_layers:
        item.data.uv_layers.remove(item.data.uv_layers[0])
    item.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=2 / side)
    bpy.ops.object.mode_set(mode="OBJECT")
    material = bpy.data.materials.new(item.name)
    material.use_nodes = True
    tree = material.node_tree
    shader = base_shader(material)
    item.data.materials.clear()
    item.data.materials.append(material)
    item.data.polygons.foreach_set("material_index", [0] * len(item.data.polygons))
    hidden = [modifier for modifier in item.modifiers if modifier.show_render]
    for modifier in hidden:
        modifier.show_render = False
    scene.render.engine = "CYCLES"
    scene.cycles.device, scene.cycles.samples, scene.cycles.use_denoising = "CPU", 1, False
    reach = max(original.dimensions.length, 1e-5)
    original.hide_render = False
    original.select_set(True)
    nodes = {}
    for channel in ("color", "surface", "relief"):
        image = bpy.data.images.new(
            f"{item.name}_{channel}", side, side, is_data=channel != "color"
        )
        nodes[channel] = tree.nodes.new("ShaderNodeTexImage")
        nodes[channel].image = image
        tree.nodes.active = nodes[channel]
        if channel == "relief":
            restore_shader(original)
        else:
            show_channel(original, channel)
        bpy.ops.object.bake(
            type="NORMAL" if channel == "relief" else "EMIT",
            use_selected_to_active=True,
            cage_extrusion=reach * 0.012,
            max_ray_distance=reach * 0.03,
            margin=6,
            use_clear=True,
        )
        image.pack()
    original.select_set(False)
    for modifier in hidden:
        modifier.show_render = True
    tree.links.new(nodes["color"].outputs["Color"], shader.inputs["Base Color"])
    split = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(nodes["surface"].outputs["Color"], split.inputs[0])
    tree.links.new(split.outputs[1], shader.inputs["Roughness"])
    tree.links.new(split.outputs[2], shader.inputs["Metallic"])
    relief = tree.nodes.new("ShaderNodeNormalMap")
    tree.links.new(nodes["relief"].outputs["Color"], relief.inputs["Color"])
    tree.links.new(relief.outputs["Normal"], shader.inputs["Normal"])


def can_repaint(items):
    """Glass, light and many parts are left to someone with an eye for them."""
    if not items or len(items) > 4:
        return False
    for item in items:
        for slot in item.material_slots:
            shader = base_shader(slot.material)
            if (
                shader is None
                or shader.inputs["Alpha"].links
                or shader.inputs["Alpha"].default_value < 1
            ):
                return False
            if (
                shader.inputs["Emission Color"].links
                and shader.inputs["Emission Strength"].default_value > 0
            ):
                return False
    return True


def lighten(job, before, size, report):
    """Bring the triangles down to the budget, or as low as the shape allows."""
    items = [
        item for item in meshes() if not item.data.shape_keys and len(item.data.polygons) >= 50
    ]
    if not items:
        return
    for item in items:
        if item.data.users > 1:
            item.data = item.data.copy()
    full = {item: item.data.copy() for item in items}
    wanted = job["triangles"]
    spare = 0
    while True:
        ratio = (wanted - spare) / triangles()
        for item in items:
            simplify(item, ratio)
            mend(item, job)
        extra = triangles() - wanted
        if extra > 0 and not spare and extra < wanted / 2:
            # The filled holes cost triangles: start again and leave room for them.
            spare = round(extra * 1.1)
            for item in items:
                item.data = full[item].copy()
            continue
        shift = distance(before, surface(), size)
        if shift["largest"] <= job["largest_shift"] or wanted * 1.6 >= report["triangles_before"]:
            return
        report["budget_too_low"] = True
        wanted, spare = round(wanted * 1.6), 0
        for item in items:
            item.data = full[item].copy()


def smooth(item):
    """The old normals belong to the old shape: compute them again."""
    data = item.data
    if "custom_normal" in data.attributes:
        data.attributes.remove(data.attributes["custom_normal"])
    data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
    if hasattr(data, "set_sharp_from_angle"):
        data.set_sharp_from_angle(angle=math.radians(45))
    data.update()


def reduce_textures(side, report):
    for image in bpy.data.images:
        width, height = image.size
        if max(width, height) <= side or not image.has_data and not image.packed_file:
            continue
        factor = side / max(width, height)
        image.scale(max(1, round(width * factor)), max(1, round(height * factor)))
        # Without this, the exporter would copy the original bytes.
        image.pack()
        report["textures_reduced"] += 1


def make_opaque():
    for material in bpy.data.materials:
        for node in material.node_tree.nodes if material.node_tree else []:
            if node.type != "BSDF_PRINCIPLED":
                continue
            socket = node.inputs["Alpha"]
            for link in list(socket.links):
                material.node_tree.links.remove(link)
            socket.default_value = 1.0


def place(job):
    """Move and scale the whole model through its root objects."""
    low, high = bounds()
    # The importer turned the model: up is Z here and Y in the game.
    height = high.z - low.z
    scale = job["height"] / height if job["height"] and height > 0 else 1.0
    change = Matrix.Scale(scale, 4)
    if job["pivot"]:
        base = Vector(((low.x + high.x) / 2, (low.y + high.y) / 2, low.z))
        change = change @ Matrix.Translation(-base)
    if change == Matrix.Identity(4):
        return
    roots = [item for item in bpy.context.scene.objects if item.parent is None]
    if any(item.animation_data and item.animation_data.action for item in roots):
        # An animated root would undo the move at the first frame.
        holder = bpy.data.objects.new("Root", None)
        bpy.context.scene.collection.objects.link(holder)
        for item in roots:
            item.parent = holder
        roots = [holder]
    for item in roots:
        item.matrix_world = change @ item.matrix_world
    bpy.context.view_layer.update()


def apply_scale():
    for item in meshes():
        scale = [abs(axis) for axis in item.scale]
        if max(scale) <= 1.02 * min(scale) or item.children or item.data.users > 1:
            continue
        if item.data.shape_keys or any(m.type == "ARMATURE" for m in item.modifiers):
            continue
        item.data.transform(Matrix.Diagonal((*item.scale, 1)))
        item.scale = (1, 1, 1)
    bpy.context.view_layer.update()


def add_collision():
    points, _faces = surface()
    shape = bmesh.new()
    for point in points[:: max(1, len(points) // 20000)]:
        shape.verts.new(point)
    hull = bmesh.ops.convex_hull(shape, input=shape.verts)
    unused = {
        item
        for item in hull["geom_interior"] + hull["geom_unused"]
        if isinstance(item, bmesh.types.BMVert)
    }
    bmesh.ops.delete(shape, geom=list(unused), context="VERTS")
    data = bpy.data.meshes.new("Collision")
    shape.to_mesh(data)
    shape.free()
    # Godot reads this ending as "make a collision shape and hide the mesh".
    item = bpy.data.objects.new("Collision-convcolonly", data)
    bpy.context.scene.collection.objects.link(item)
    if len(data.polygons) > 60:
        simplify(item, 60 / len(data.polygons))


def picture(path):
    """A small picture, drawn by the processor so that no window is needed."""
    scene = bpy.context.scene
    low, high = bounds()
    middle, size = (low + high) / 2, max((high - low).length, 1e-4)
    camera = bpy.data.objects.new("Shot", bpy.data.cameras.new("Shot"))
    scene.collection.objects.link(camera)
    direction = Vector((0.75, -1.0, 0.5)).normalized()
    camera.location = middle + direction * size * 1.55
    camera.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    camera.data.lens, camera.data.clip_start, camera.data.clip_end = 50, size / 1000, size * 10
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    scene.collection.objects.link(sun)
    sun.data.energy, sun.rotation_euler = 3.0, (0.7, 0.15, 0.6)
    world = bpy.data.worlds.new("Shot")
    scene.world, world.use_nodes = world, True
    background = next(node for node in world.node_tree.nodes if node.type == "BACKGROUND")
    background.inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
    background.inputs["Strength"].default_value = 0.7
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.cycles.device, scene.cycles.samples, scene.cycles.use_denoising = "CPU", 12, False
    scene.render.resolution_x = scene.render.resolution_y = PICTURE
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    for item in (camera, sun):
        bpy.data.objects.remove(item)


def repair(job):
    folder = Path(job["folder"])
    open_model(Path(job["input"]))
    report = {"points_merged": 0, "crumbs_removed": 0, "holes_filled": 0, "textures_reduced": 0}
    if job["pictures"]:
        picture(folder / "before.png")
    before = surface()
    low, high = bounds()
    size = (high - low).length
    count = triangles()
    report["triangles_before"] = count
    apply_scale()
    if job["opaque"]:
        make_opaque()
    lighter = bool(job["triangles"]) and count > job["triangles"]
    originals = {}
    if lighter and job["repaint"] and can_repaint(meshes()):
        originals = {item: copy_of(item) for item in meshes()}
        for twin in originals.values():
            bpy.context.scene.collection.objects.unlink(twin)
    seen = set()
    job["without_crumbs"] = set()
    changed = bool(job["crumbs"] or job["holes"] or job["turn"] or job["normals"])
    fixed_shape = []
    for item in meshes():
        if item.data in seen:
            continue
        seen.add(item.data)
        if item.data.shape_keys:
            # Expressions are stored point by point: the shape must not change.
            fixed_shape.append(item.name)
            continue
        if changed or job["triangles"]:
            clean(item, job, report)
    if lighter:
        lighten(job, before, size, report)
        changed = True
    if changed:
        for item in meshes():
            if not item.data.shape_keys:
                smooth(item)
    for item, original in originals.items():
        bpy.context.scene.collection.objects.link(original)
        repaint(item, original, job["texture"] or 1024)
        bpy.data.objects.remove(original)
        report["textures_repainted"] = report.get("textures_repainted", 0) + 1
    if originals:
        bpy.ops.outliner.orphans_purge(do_recursive=True)
    if job["texture"]:
        reduce_textures(job["texture"], report)
    bpy.context.view_layer.update()
    report["shape_shift_percent"] = distance(before, surface(), size)
    if job["pictures"]:
        picture(folder / "after.png")
    place(job)
    if job["collision"]:
        add_collision()
        report["collision"] = True
    report["triangles_after"] = triangles()

    if fixed_shape:
        report["left_as_is"] = fixed_shape
    bpy.ops.export_scene.gltf(
        filepath=str(folder / "repaired.glb"),
        export_format="GLB",
        export_animations=True,
        export_extras=True,
        export_cameras=False,
        export_lights=False,
    )
    return report


def main():
    path = Path(sys.argv[sys.argv.index("--") + 1])
    job = json.loads(path.read_text(encoding="utf-8"))
    try:
        result = {"status": "passed", "report": repair(job), "blender": bpy.app.version_string}
    except Exception as error:
        text = traceback.format_exc()
        result = {
            "status": "failed",
            "failure": {"kind": "blender", "message": str(error), "log": text},
        }
    out = Path(job["folder"]) / "result.json"
    part = out.with_suffix(".tmp")
    part.write_text(json.dumps(result), encoding="utf-8")
    part.replace(out)


main()

"""Optional adapter for an existing microsoft/TRELLIS.2 Python environment."""

import argparse
import os
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--weights", required=True, type=Path)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    if not args.weights.is_dir() or args.target.exists():
        parser.error("Select an existing model directory and a new destination")
    os.environ.setdefault("PYTORCH_CUDA_ALLOC_CONF", "expandable_segments:True")
    os.environ["HF_HUB_OFFLINE"] = "1"
    import o_voxel
    from PIL import Image
    from trellis2.pipelines import Trellis2ImageTo3DPipeline

    pipe = Trellis2ImageTo3DPipeline.from_pretrained(str(args.weights))
    pipe.low_vram = True
    pipe.cuda()
    with Image.open(args.source) as image:
        mesh = pipe.run(image, pipeline_type="512", seed=args.seed)[0]
    mesh.simplify(16777216)
    model = o_voxel.postprocess.to_glb(
        faces=mesh.faces,
        vertices=mesh.vertices,
        coords=mesh.coords,
        voxel_size=mesh.voxel_size,
        attr_layout=mesh.layout,
        attr_volume=mesh.attrs,
        aabb=[[-0.5] * 3, [0.5] * 3],
        texture_size=1024,
        decimation_target=100000,
        remesh=True,
        remesh_band=1,
        remesh_project=0,
    )
    model.export(str(args.target))


if __name__ == "__main__":
    main()

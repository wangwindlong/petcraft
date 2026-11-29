"""Bake local ambient occlusion on each pet's opaque body using Blender's BVH.
Append one normalized COLOR_0 stream to the GLB so its native skin, clips and UVs
survive byte-for-byte. Re-running replaces the same vertex colors in place.
"""
import json
import math
from pathlib import Path
import struct

from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[1] / "assets/pets"


def bake(path):
    source = path.read_bytes()
    json_length = struct.unpack_from("<I", source, 12)[0]
    model = json.loads(source[20:20 + json_length])
    data = bytearray(source[28 + json_length:])

    def stream(ref, layout):
        accessor = model["accessors"][ref]
        view = model["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        stride = view.get("byteStride", struct.calcsize(layout))
        return [struct.unpack_from(layout, data, offset + i * stride) for i in range(accessor["count"])]

    # Lights, face masks, glass and wings already have authored emissive or transparent shaders.
    surface = model["meshes"][0]["primitives"][0]
    attributes = surface["attributes"]
    vertices = [Vector(v) for v in stream(attributes["POSITION"], "<3f")]
    normals = [Vector(v).normalized() for v in stream(attributes["NORMAL"], "<3f")]
    indices_ref = surface["indices"]
    index_type = model["accessors"][indices_ref]["componentType"]
    indices = [i for i, in stream(indices_ref, {5121:"<B", 5123:"<H", 5125:"<I"}[index_type])]
    triangles = list(zip(indices[::3], indices[1::3], indices[2::3]))
    bvh = BVHTree.FromPolygons(vertices, triangles, all_triangles=True)
    radius = max(max(v[i] for v in vertices) - min(v[i] for v in vertices) for i in range(3)) * .17
    rays = []
    for j in range(24):
        z = math.sqrt((j + .5) / 24)
        r = math.sqrt(1 - z*z)
        a = j * 2.39996323
        rays.append((r*math.cos(a), r*math.sin(a), z))
    colors = bytearray()
    for point, normal in zip(vertices, normals):
        tangent = normal.orthogonal().normalized()
        across = normal.cross(tangent)
        origin = point + normal * radius * .004
        occlusion = 0
        for x, y, z in rays:
            hit = bvh.ray_cast(origin, tangent*x + across*y + normal*z, radius)[3]
            if hit is not None:
                occlusion += 1 - hit / radius
        shade = occlusion / len(rays)
        colors.extend(round(255 * (1 - amount*shade)) for amount in (.49, .46, .40))
        colors.append(255)
    if "COLOR_0" in attributes:
        accessor = model["accessors"][attributes["COLOR_0"]]
        if accessor.get("name") != "Field Atlas cavity":
            raise ValueError(f"Existing artist colors on {path.name}")
        offset = model["bufferViews"][accessor["bufferView"]]["byteOffset"]
        data[offset:offset+len(colors)] = colors
    else:
        view = len(model["bufferViews"])
        model["bufferViews"].append(dict(buffer=0, byteOffset=len(data), byteLength=len(colors), target=34962))
        attributes["COLOR_0"] = len(model["accessors"])
        model["accessors"].append(dict(name="Field Atlas cavity", bufferView=view, componentType=5121,
                                       normalized=True, count=len(vertices), type="VEC4"))
        data.extend(colors)
    model["buffers"][0]["byteLength"] = len(data)
    packed = json.dumps(model, separators=(",", ":")).encode()
    packed += b" " * (-len(packed) % 4)
    chunks = struct.pack("<I4s", len(packed), b"JSON") + packed + struct.pack("<I4s", len(data), b"BIN\0") + data
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 12+len(chunks)) + chunks)
    print(path.name, len(colors)//4, "baked vertices")


for path in sorted(ROOT.glob("*.glb")):
    bake(path)

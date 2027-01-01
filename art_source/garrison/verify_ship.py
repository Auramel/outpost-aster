"""Check the game assets before import, including texture assignment by material."""
from math import isclose
from hashlib import sha256
from prepare import MODELS, read, view


def palette(filename):
    doc, data = read(MODELS.parent / "canyon_fleet" / filename)
    textures = [sha256(view(doc, data, img["bufferView"])).hexdigest() for img in doc["images"]]
    result = {}
    for mat in doc["materials"]:
        pbr = mat["pbrMetallicRoughness"]
        factors = (*pbr.get("baseColorFactor", [1]*4), pbr.get("metallicFactor", 1),
                   pbr.get("roughnessFactor", 1), *mat.get("emissiveFactor", [0]*3))
        maps = {key: textures[doc["textures"][value["index"]]["source"]]
                for group in (mat,pbr) for key,value in group.items() if key.endswith("Texture")}
        result[mat["name"]] = factors, maps
    return doc, result


def check():
    _, original = palette("04-Orbital.glb")
    doc, hull = palette("05-Garrison.glb")
    assert set(hull) == set(original) - {"Weathered"}
    assert {node["name"] for node in doc["nodes"]} == {
        "Hull", "WingL", "WingR", "DoorL", "DoorR", "Ramp", "Skids"}
    for name, (values, maps) in hull.items():
        reference, expected = original[name]
        assert maps == expected, name
        assert all(isclose(a,b,abs_tol=1e-6) for a,b in zip(values,reference,strict=True)), name
    print("GARRISON SHIP",len(hull),"materials,",len(doc["images"]),"textures, 7 joints OK")


if __name__ == "__main__":
    check()

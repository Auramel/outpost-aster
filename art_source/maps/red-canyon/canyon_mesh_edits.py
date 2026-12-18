"""Small surgical edits of the authored Red Canyon mesh components."""

from array import array
from dataclasses import dataclass

COMPONENTS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


@dataclass
class MeshComponent:
    low: tuple[float, float, float]
    high: tuple[float, float, float]
    materials: frozenset[str]
    faces: dict[int, list[int]]

    @property
    def center(self):
        return tuple((left + right) * 0.5 for left, right in zip(self.low, self.high))


def components(source, name):
    """Collect connected triangle pieces across coincident material boundaries."""
    parents = []
    coordinates = []
    position_indices = {}
    triangle_lists = []
    for primitive_index, primitive in enumerate(source.primitives(name)):
        _, vertices = source.attribute(primitive["attributes"]["POSITION"])
        points = list(zip(vertices[::3], vertices[1::3], vertices[2::3]))
        vertex_ids = []
        for point in points:
            key = tuple(round(axis, 5) for axis in point)
            index = position_indices.setdefault(key, len(coordinates))
            if index == len(coordinates):
                coordinates.append(point)
                parents.append(index)
            vertex_ids.append(index)
        _, indices = source.attribute(primitive["indices"])
        for start in range(0, len(indices), 3):
            triangle = tuple(indices[start:start + 3])
            a, b, c = (vertex_ids[index] for index in triangle)
            first = _root(parents, a)
            parents[_root(parents, b)] = first
            parents[_root(parents, c)] = first
            triangle_lists.append((primitive_index, triangle, (a, b, c)))

    pieces = {}
    materials = source.document["materials"]
    for primitive_index, triangle, vertices in triangle_lists:
        point_indices, material_names, faces = pieces.setdefault(
            _root(parents, vertices[0]), (set(), set(), {}))
        point_indices.update(vertices)
        material = source.primitives(name)[primitive_index].get("material")
        if material is not None:
            material_names.add(materials[material]["name"])
        faces.setdefault(primitive_index, []).extend(triangle)
    for vertex_ids, material_names, faces in pieces.values():
        axes = tuple(zip(*(coordinates[index] for index in vertex_ids)))
        yield MeshComponent(tuple(map(min, axes)), tuple(map(max, axes)), frozenset(material_names), faces)


def _root(parents, index):
    while parents[index] != index:
        parents[index] = parents[parents[index]]
        index = parents[index]
    return index


def replace_components(source, name, select):
    """Select True to retain a piece, None to remove it, or a point/normal transform."""
    originals = source.primitives(name)
    selected = [[] for _ in originals]
    for piece in components(source, name):
        transform = select(piece)
        if transform is not None:
            for index, faces in piece.faces.items():
                selected[index].append((transform, faces))
    for primitive, subsets in zip(originals, selected):
        if not subsets:
            continue
        attributes = {}
        for semantic, identifier in primitive["attributes"].items():
            schema, original = source.attribute(identifier)
            attributes[semantic] = (schema, original, array(original.typecode))
        indices = array("I")
        for transform, faces in subsets:
            reused = {}
            for vertex in faces:
                if vertex not in reused:
                    reused[vertex] = len(attributes["POSITION"][2]) // 3
                    for semantic, (schema, original, changed) in attributes.items():
                        width = WIDTHS[schema["type"]]
                        row = original[vertex * width:(vertex + 1) * width]
                        if transform is not True:
                            if semantic == "POSITION":
                                row = transform.point(*row)
                            elif semantic == "NORMAL":
                                row = transform.normal(*row)
                        changed.extend(row)
                indices.append(reused[vertex])
        yield {
            "attributes": {semantic: append_attribute(source, changed, schema, semantic)
                           for semantic, (schema, _, changed) in attributes.items()},
            "indices": append_attribute(source, indices, {"componentType": 5125, "type": "SCALAR"}),
            **({"material": primitive["material"]} if "material" in primitive else {}),
        }


def append_attribute(source, values, schema, semantic=""):
    accessor = {key: schema[key] for key in ("componentType", "type", "normalized") if key in schema}
    width = WIDTHS[accessor["type"]]
    accessor["count"] = len(values) // width
    if semantic == "POSITION":
        accessor["min"] = [min(values[axis::3]) for axis in range(3)]
        accessor["max"] = [max(values[axis::3]) for axis in range(3)]
    index = len(source.document["accessors"])
    source.document["accessors"].append(accessor)
    source.virtual_attributes[index] = values
    return index


def add_box(source, name, low, high, material):
    """Add an axis-aligned solid panel in raw GLB coordinates with an existing material."""
    x0, y0, z0 = low
    x1, y1, z1 = high
    corners = ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
               (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))
    faces = (((0, 3, 2, 1), (0, 0, -1)), ((4, 5, 6, 7), (0, 0, 1)),
             ((0, 4, 7, 3), (-1, 0, 0)), ((1, 2, 6, 5), (1, 0, 0)),
             ((0, 1, 5, 4), (0, -1, 0)), ((3, 7, 6, 2), (0, 1, 0)))
    vertices, normals, indices = array("f"), array("f"), array("I")
    for quad, normal in faces:
        start = len(vertices) // 3
        for index in quad:
            vertices.extend(corners[index])
            normals.extend(normal)
        indices.extend(start + index for index in (0, 1, 2, 0, 2, 3))
    vector = {"componentType": 5126, "type": "VEC3"}
    material_indices = {spec["name"]: index for index, spec in enumerate(source.document["materials"])}
    material_index = material_indices[material]
    attributes = {
        "POSITION": append_attribute(source, vertices, vector, "POSITION"),
        "NORMAL": append_attribute(source, normals, vector),
    }
    color = _authored_color(source, material_index)
    if color is not None:
        color_schema = {"componentType": 5126, "type": "VEC3" if len(color) == 3 else "VEC4"}
        vertex_colors = array("f", color * (len(vertices) // 3))
        attributes["COLOR_0"] = append_attribute(source, vertex_colors, color_schema)
    source.add_primitives(name, [{
        "attributes": attributes,
        "indices": append_attribute(source, indices, {"componentType": 5125, "type": "SCALAR"}),
        "material": material_index,
    }])


def _authored_color(source, material_index):
    # The source oxide materials put the surface palette in vertex colors.
    # Take a typical color from the same material for these new flat pieces.
    if not hasattr(source, "panel_colors"):
        source.panel_colors = {}
    if material_index not in source.panel_colors:
        color = None
        for mesh in source.document["meshes"]:
            for primitive in mesh["primitives"]:
                if primitive["material"] != material_index or "COLOR_0" not in primitive["attributes"]:
                    continue
                schema, values = source.attribute(primitive["attributes"]["COLOR_0"])
                width = WIDTHS[schema["type"]]
                color = tuple(sum(values[offset::width]) / schema["count"] for offset in range(width))
                break
            if color is not None:
                break
        source.panel_colors[material_index] = color
    return source.panel_colors[material_index]

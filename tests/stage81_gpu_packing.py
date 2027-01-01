"""R2 vertex packing trial for a private stage 8.1 Release export.

From the project directory (or omit the wrapper for automatic supervision):
python3 -B scripts/oa_workspace.py run --task high81 --expect-gb 4 -- \
 python3.13 -B tests/stage81_gpu_packing.py pack81 --visual --cases ground/1500/71 air/1500/71
python3.13 -B tests/stage81_gpu_packing.py pack81 --reuse --cases air/1500/71 air/1500/83
python3.13 -B tests/stage81_gpu_packing.py pack81 --reuse --trace --cases air/1500/71
python3.13 -B tests/stage81_gpu_packing.py pack81 --release-pack

Normal and profiled pairs are independent. Same asset checks in both arms
before warmup. At the final boundary, count vertices in active fixed pages
times instance count. This is potential input at that instant, not measured
traffic, unique vertex invocations or whole-window coverage. Check pairs.csv
and levels.csv in .tools/results/high81/pack81. Reject speed claims if frame
costs, population or submitted primitives drift between paired windows.

Visual mode swaps only eligible meshes after combat has stopped, then
restores the originals. Inspect day/thermal stock, packed and restored PNGs
under visual/B19/window-*/high_*. Compare silhouette, thin seams, normals
and highlights at native pixel scale. Use stock versus restored to identify
animation/noise. The thermal check uses the swarm shader without scope UI.
All six captures use the same pose. Visual windows never enter pairs.csv.
"""
import argparse
from contextlib import contextmanager
import json
from math import isfinite
import os
from pathlib import Path
import struct
from unittest.mock import patch

import stage81_gpu as gpu

HERE = Path(__file__).resolve()
ARMS = ("stock", "packed")
MODE = "ASTER_PACK81"
LIMITS = dict(pos=0.00005, uv=0.045/2048, normal=0.003, tangent=0.003, bitangent=0.003)

PROBE = r'''extends RefCounted

# Diagnostic export only. Run the same construction checks before warmup in
# both arms. Never repack the source, shadows or transparent geometry.
const FORMAT := 0x800001017
const FAMILIES := ["ground", "flyer", "tank", "catapult", "kamikaze", "transporter", "ram", "shooter", "super_tank"]
const POS := 0.00005 # metres in the local mesh
const UV := 0.045 / 2048.0
const BASIS := 0.003 # chord, about 0.172 degrees
const FACE_COS := 0.999847695 # one degree
var arm := OS.get_environment("ASTER_PACK81")
var approved := {}
var levels := []
var shots := []
var excluded := {"casters":0, "other":0}
var setup_us := 0

func _reason(text: String, item: Dictionary) -> ArrayMesh:
	item.reject = text
	return null

func _compare(raw: Array, decoded: Array, item: Dictionary, seams: Dictionary) -> String:
	var p: PackedVector3Array = raw[Mesh.ARRAY_VERTEX]
	var q: PackedVector3Array = decoded[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = raw[Mesh.ARRAY_NORMAL]
	var m: PackedVector3Array = decoded[Mesh.ARRAY_NORMAL]
	var t: PackedFloat32Array = raw[Mesh.ARRAY_TANGENT]
	var u: PackedFloat32Array = decoded[Mesh.ARRAY_TANGENT]
	var a: PackedVector2Array = raw[Mesh.ARRAY_TEX_UV]
	var b: PackedVector2Array = decoded[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = raw[Mesh.ARRAY_INDEX]
	if idx != decoded[Mesh.ARRAY_INDEX] or idx.is_empty() or idx.size() % 3:
		return "index"
	if q.size() != p.size() or n.size() != p.size() or m.size() != p.size() or t.size() != p.size() * 4 or u.size() != t.size() or a.size() != p.size() or b.size() != p.size():
		return "channels"
	for i in p.size():
		var j := i * 4
		var left := Vector3(t[j], t[j+1], t[j+2])
		var right := Vector3(u[j], u[j+1], u[j+2])
		if not (p[i].is_finite() and q[i].is_finite() and n[i].is_finite() and m[i].is_finite() and
				left.is_finite() and right.is_finite() and a[i].is_finite() and b[i].is_finite()):
			return "nonfinite"
		if t[j+3] != u[j+3] or absf(t[j+3]) != 1.:
			return "handedness"
		var pos := p[i].distance_to(q[i])
		var uv := a[i].distance_to(b[i])
		var nor := n[i].distance_to(m[i])
		var tangent := left.distance_to(right)
		var bitangent := n[i].cross(left).distance_to(m[i].cross(right))
		item.pos = maxf(item.pos, pos)
		item.uv = maxf(item.uv, uv)
		item.normal = maxf(item.normal, nor)
		item.tangent = maxf(item.tangent, tangent)
		item.bitangent = maxf(item.bitangent, bitangent)
		if pos > POS or uv > UV or nor > BASIS or tangent > BASIS or bitangent > BASIS:
			return "precision"
		# Include every directional subset of the LOD. Reject newly merged
		# seams and any split of a formerly identical vertex.
		if seams.p.get(p[i], q[i]) != q[i] or seams.q.get(q[i], p[i]) != p[i]:
			return "position_seam"
		if seams.a.get(a[i], b[i]) != b[i] or seams.b.get(b[i], a[i]) != a[i]:
			return "uv_seam"
		seams.p[p[i]] = q[i]
		seams.q[q[i]] = p[i]
		seams.a[a[i]] = b[i]
		seams.b[b[i]] = a[i]
		var fwd := [p[i], n[i], left, t[j+3]]
		var inv := [q[i], m[i], right, u[j+3]]
		if seams.fwd.get(fwd, inv) != inv or seams.inv.get(inv, fwd) != fwd:
			return "basis_seam"
		seams.fwd[fwd] = inv
		seams.inv[inv] = fwd
	for i in range(0, idx.size(), 3):
		var x := idx[i]
		var y := idx[i+1]
		var z := idx[i+2]
		if mini(x, mini(y, z)) < 0 or maxi(x, maxi(y, z)) >= p.size():
			return "index_range"
		var f := (p[y]-p[x]).cross(p[z]-p[x])
		var g := (q[y]-q[x]).cross(q[z]-q[x])
		var area := f.length()
		var packed := g.length()
		if not is_finite(area) or not is_finite(packed) or area <= 0. or packed <= 0.:
			return "degenerate"
		if absf(packed / area - 1.) > .02 or f.dot(g) < FACE_COS * area * packed:
			return "winding_or_area"
		var original_uv := (a[y]-a[x]).cross(a[z]-a[x])
		var packed_uv := (b[y]-b[x]).cross(b[z]-b[x])
		if signf(original_uv) != signf(packed_uv) or absf(packed_uv-original_uv) > .1 * absf(original_uv):
			return "uv_orientation_or_area"
	return ""

func _encode(mesh: ArrayMesh, source_count: int, item: Dictionary, seams: Dictionary) -> ArrayMesh:
	if mesh.shadow_mesh or mesh.get_surface_count() != 1 or mesh.get_blend_shape_count():
		return _reason("shadow_or_blend", item)
	var desc: Dictionary = mesh.get("_surfaces")[0]
	var count: int = desc.vertex_count
	if desc.format != FORMAT or desc.primitive != Mesh.PRIMITIVE_TRIANGLES or count < 3 or count >= source_count or count + 2 >= 65536 or desc.has("lods"):
		return _reason("layout_or_no_compaction", item)
	if desc.vertex_data.size() != count * 20 or desc.attribute_data.size() != count * 8 or desc.index_data.size() != desc.index_count * 2:
		return _reason("source_stride", item)
	var raw := mesh.surface_get_arrays(0)
	var arrays := raw.duplicate()
	# The native compacted descriptor deliberately keeps the full local
	# AABB. Anchor the encoder to that grid, including on reduced subsets.
	# Two unindexed staging endpoints are removed from all three streams
	# before creating the final private mesh. No submitted vertex is added.
	var box: AABB = desc.aabb
	var p: PackedVector3Array = raw[Mesh.ARRAY_VERTEX].duplicate()
	var n: PackedVector3Array = raw[Mesh.ARRAY_NORMAL].duplicate()
	var t: PackedFloat32Array = raw[Mesh.ARRAY_TANGENT].duplicate()
	var uv: PackedVector2Array = raw[Mesh.ARRAY_TEX_UV].duplicate()
	if p.size() != count or n.size() != count or t.size() != count * 4 or uv.size() != count or not box.is_finite() or not box.has_volume():
		return _reason("source_channels", item)
	for i in count:
		var j := i * 4
		var point := uv[i]
		var tangent := Vector3(t[j], t[j+1], t[j+2])
		if not (p[i].is_finite() and n[i].is_finite() and tangent.is_finite() and n[i].is_normalized() and tangent.is_normalized()):
			return _reason("invalid_input", item)
		if absf(n[i].dot(tangent)) > BASIS or absf(t[j+3]) != 1.:
			return _reason("invalid_frame", item)
		if not point.is_finite() or point.x < 0. or point.y < 0. or point.x > 1. or point.y > 1.:
			return _reason("uv_scale", item)
	p.append(box.position)
	p.append(box.end)
	for i in 2:
		n.append(Vector3.BACK)
		t.append_array(PackedFloat32Array([1., 0., 0., 1.]))
		uv.append(Vector2.ZERO)
	arrays[Mesh.ARRAY_VERTEX] = p
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TANGENT] = t
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var staging := ArrayMesh.new()
	staging.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	if staging.get_surface_count() != 1:
		return _reason("encoder", item)
	var blob: Dictionary = staging.get("_surfaces")[0]
	var bytes: PackedByteArray = blob.vertex_data
	if blob.format != (FORMAT | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES) or blob.vertex_count != count+2 or bytes.size() != (count+2)*12 or blob.attribute_data.size() != (count+2)*4:
		return _reason("packed_stride", item)
	if blob.index_data != desc.index_data or not box.is_equal_approx(blob.aabb) or blob.get("uv_scale", Vector4.ZERO) != Vector4.ZERO:
		return _reason("packed_grid", item)
	var data := desc.duplicate()
	data.format = blob.format
	if blob.has("uv_scale"):
		data.uv_scale = blob.uv_scale
	data.vertex_data = bytes.slice(0, count*8) + bytes.slice((count+2)*8, (count+2)*8+count*4)
	data.attribute_data = blob.attribute_data.slice(0, count*4)
	var result := ArrayMesh.new()
	result.set("_surfaces", [data])
	if result.get_surface_count() != 1 or result.shadow_mesh or mesh.get_aabb() != result.get_aabb() or result.surface_get_material(0) != mesh.surface_get_material(0):
		return _reason("bound_or_material", item)
	var stored: Dictionary = result.get("_surfaces")[0]
	for key in ["format", "primitive", "vertex_count", "index_count", "aabb", "index_data", "attribute_data", "vertex_data"]:
		if data[key] != stored[key]:
			return _reason("roundtrip", item)
	var reason := _compare(raw, result.surface_get_arrays(0), item, seams)
	if reason != "":
		return _reason(reason, item)
	return result

func inspect(mesh: ArrayMesh, source: Dictionary, models: Array, count: int, casts: bool, shell: bool, joint: bool) -> void:
	# Forward+ fetches the unpack AABB from the color surface even when
	# shadow_mesh supplies a different stream. Leave every caster intact.
	if casts:
		excluded.casters += 1
		return
	var original := mesh.surface_get_material(0) as StandardMaterial3D
	if not (shell or joint) or not original or original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or source.format != FORMAT:
		excluded.other += 1
		return
	var name := mesh.resource_name
	var r2 := false
	for family: String in FAMILIES:
		if name.begins_with(family + "_"):
			r2 = true
			break
	if not r2 or not name.ends_with("Mesh"):
		excluded.other += 1
		return
	var start := Time.get_ticks_usec()
	if count <= 0 or models[0] != mesh or (models.size()-1) % count:
		push_error("Unexpected fixed LOD layout")
		return
	var width := int((models.size()-1)/count)
	for lod in count:
		var first := 1 + width * lod
		var item := {"name":name, "lod":lod+1, "type":"shell" if shell else "joint", "reject":"",
			"variants":0, "vertices":0, "pos":0., "uv":0., "normal":0., "tangent":0., "bitangent":0.}
		var seams := {"p":{}, "q":{}, "a":{}, "b":{}, "fwd":{}, "inv":{}}
		var built := {}
		for i in range(first, first+width):
			var base: ArrayMesh = models[i]
			if built.has(base):
				continue
			var compact := _encode(base, source.vertex_count, item, seams)
			if not compact:
				break
			built[base] = compact
		if item.reject == "":
			# One unsafe subset vetoes this whole LOD in every direction.
			# Publish only after all checks, preserving shared instances.
			item.variants = built.size()
			for base: ArrayMesh in built:
				var chosen: ArrayMesh = built[base] if arm == "packed" else base
				var vertices := base.surface_get_array_len(0)
				approved[chosen] = {"vertices":vertices, "alt":built[base] if arm == "visual" else null}
				item.vertices += vertices
			if arm == "packed":
				for i in range(first, first+width):
					models[i] = built[models[i]]
		levels.append(item)
	setup_us += Time.get_ticks_usec() - start

func _images(view: Node, game: Node, meter: RefCounted) -> void:
	var tree := game.get_tree()
	var window := game.get_window()
	var paused := tree.paused
	var hud: bool = game.hud.visible
	tree.paused = true
	game.hud.hide()
	var active := {}
	var pose := {}
	for batch: MultiMesh in view._batches:
		if batch.visible_instance_count > 0 and approved.has(batch.mesh):
			active[batch] = batch.mesh
			pose[batch] = [batch.visible_instance_count, batch.buffer.duplicate()]
	var path := OS.get_environment("ASTER_MARCH_DIR")
	for thermal in [false, true]:
		view.thermal(ShaderMaterial.new() if thermal else null)
		for kind: String in ["stock", "packed", "restored"]:
			for batch: MultiMesh in active:
				batch.mesh = approved[active[batch]].alt if kind == "packed" else active[batch]
			for i in 6:
				await RenderingServer.frame_post_draw
			var label := ("thermal-" if thermal else "day-") + kind
			for batch: MultiMesh in active:
				var expected: ArrayMesh = approved[active[batch]].alt if kind == "packed" else active[batch]
				if batch.mesh != expected or pose[batch] != [batch.visible_instance_count, batch.buffer]:
					push_error("Packing changed page or transforms")
			var frame: Dictionary = meter._state("full")
			frame["name"] = label
			frame["pages"] = active.size()
			shots.append(frame)
			var image := window.get_texture().get_image()
			if image.save_png(path.path_join(label+".png")) != OK:
				push_error("Cannot save " + label)
	view.thermal(null)
	game.hud.visible = hud
	tree.paused = paused

func finish(view: Node, game: Node, meter: RefCounted) -> void:
	var pages := 0
	var all_vertices := 0
	var vertices := 0
	var changed := 0
	for batch: MultiMesh in view._batches:
		if batch.visible_instance_count > 0 and batch.mesh is ArrayMesh:
			all_vertices += (batch.mesh as ArrayMesh).surface_get_array_len(0) * batch.visible_instance_count
		if batch.visible_instance_count > 0 and approved.has(batch.mesh):
			pages += 1
			vertices += int(approved[batch.mesh].vertices) * batch.visible_instance_count
			if (batch.mesh as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES:
				changed += 1
	if arm == "visual":
		await _images(view, game, meter)
	print("GPU81_PACK ", JSON.stringify({"arm":arm, "levels":levels, "excluded":excluded, "setup_us":setup_us,
		"all_vertices":all_vertices, "pages":pages, "changed":changed, "vertices":vertices, "images":shots}))
'''


def case(text):
    spec = gpu.specification(text)
    if spec[0] != "high" or spec[1] not in ("ground", "air"):
        raise ValueError("Use High ground or air on a fixed camera")
    return spec


def verify(record, arm, folder, end):
    counts = ("pages", "changed", "vertices", "all_vertices", "setup_us")
    if (arm not in (*ARMS, "visual") or record["arm"] != arm or
            any(type(record[k]) != int or record[k] < 0 for k in counts) or
            record["excluded"]["casters"] <= 0 or record["vertices"] > record["all_vertices"] or
            record["changed"] != (record["pages"] if arm == "packed" else 0)):
        raise ValueError(f"Incorrect packing mode or counts in {folder}")
    passed = 0
    for level in record["levels"]:
        if not level["name"].endswith("Mesh") or level["lod"] <= 0 or level["type"] not in ("shell", "joint"):
            raise ValueError(f"Unexpected candidate {level}")
        if level["reject"]:
            if level["variants"] or level["vertices"]:
                raise ValueError(f"Partially accepted LOD {level}")
            continue
        if (min(level["variants"], level["vertices"]) <= 0 or
                any(not isfinite(level[k]) or not 0 <= level[k] <= limit for k, limit in LIMITS.items())):
            raise ValueError(f"Unsafe LOD {level}")
        passed += 1
    if not passed or not record["pages"] or not record["vertices"]:
        raise ValueError(f"No safe active pages. Inconclusive. See GPU81_PACK in {folder}/battle.log")
    labels = [f"{mode}-{arm}" for mode in ("day", "thermal") for arm in (*ARMS, "restored")]
    if [image["name"] for image in record["images"]] != (labels if arm == "visual" else []):
        raise ValueError("Missing or unexpected packing captures")
    for image in record["images"]:
        gpu.validate_state(image, "high", "full")
        fixed = ("step", "pending", "clock", "eye", "fov", "far", "storm", "swarm",
                 "sun", "cascades", "shadow_range", "lamps", "local_shadow", "film", "lod", "texture_bias")
        if image["pages"] != record["pages"] or any(image[key] != end[key] for key in fixed):
            raise ValueError("Changed pose, settings or camera in " + image["name"])
        path = gpu.checked(folder / (image["name"] + ".png"))
        with path.open("rb") as stream:
            header = stream.read(24)
        if (header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" or
                struct.unpack(">II", header[16:]) != (3440, 1440)):
            raise ValueError(f"Unexpected capture {path}")
    return dict(packing=arm, accepted=passed, considered=len(record["levels"]),
                setup_ms=record["setup_us"]/1000, eligible_pages=record["pages"],
                changed_pages=record["changed"], eligible_vertices=record["vertices"],
                all_vertices=record["all_vertices"], eligible_pct=100*record["vertices"]/record["all_vertices"],
                potential_bytes=12*record["vertices"])


@contextmanager
def diagnostic(records):
    # Reuse the complete Release, G15, CPU, combat and Metal checks. Only
    # this script sees the extended fingerprint, probe and pre-commit gate.
    inputs, instrument, read = gpu.inputs, gpu.instrument, gpu.read_window

    def fingerprint():
        result = inputs()
        result["driver"][HERE.name] = gpu.gm.digest(HERE)
        return result

    def probe(project):
        lease = gpu.checked(Path(os.environ["OA_TASK_DIR"]))
        if lease.parent != gpu.BASE or not gpu.checked(project).is_relative_to(lease):
            raise ValueError("Only a disposable high81 workspace is allowed")
        instrument(project)
        path = gpu.checked(project / "stage81_pack.gd")
        if path.exists():
            raise FileExistsError(path)
        path.write_text(PROBE)
        view = gpu.checked(project / "scripts/swarm_march_view.gd")
        fixed = "\treturn [models, edges, savings] if report else [models, edges]"
        gpu.gm.inject(view, [
            ("var _batches:", 'var pack81 := preload("res://stage81_pack.gd").new()\nvar _batches:'),
            (fixed, "\tif report:\n\t\tpack81.inspect(mesh, surface, models, edges.size(), casts, directional, enclosed)\n" + fixed),
        ])
        meter = "get_tree().root.get_child(0).meter.gpu81"
        stop = f"\tawait {meter}.finish()"
        gpu.gm.inject(gpu.checked(project / "scripts/swarm_battle.gd"), [
            (stop, f"\tawait view.pack81.finish(view, game, {meter})\n" + stop),
        ])

    def validate(out, tag, task):
        spec, kind, variant, sequence = task
        arm = out.name
        if (case("/".join(map(str, spec))) != spec or kind not in ("live", "metal")
                or (arm == "visual" and kind != "live") or variant != "full" or sequence):
            raise ValueError(task)
        row, shots = read(out, tag, task)
        folder = gpu.checked(out / gpu.LABEL / tag / "_".join(map(str, spec)))
        log = gpu.checked(folder / "battle.log").read_text()
        record = gpu.report.line(log, "GPU81_PACK")
        end = gpu.report.line(log, "GPU81")["edges"][-1]
        row.update(verify(record, arm, folder, end))
        # Never let a mismatch poison a resumable manifest, even when seed
        # 83 ran packed first. Compare the actual decisions and all errors.
        fixed = ("machine", "eye", "fov", "far", "opening", "guns_initial", "storm", "sun",
                 "sun_shadow", "cascades", "shadow_range", "lod", "texture_bias", "film")
        group = records.setdefault((spec, kind), {})
        for old, levels, excluded in group.values():
            if (any(old[k] != row[k] for k in fixed) or levels != record["levels"]
                    or excluded != record["excluded"]):
                raise ValueError(f"Unpaired camera, setup or packing decisions in {folder}")
        group[arm] = row, record["levels"], record["excluded"]
        return row, shots

    with (patch.object(gpu, "inputs", fingerprint), patch.object(gpu, "instrument", probe),
          patch.object(gpu, "read_window", validate)):
        yield


def report(out, records):
    levels, pairs = [], []
    for (spec, kind), arms in records.items():
        ident = dict(zip(("quality", "case", "n", "key"), spec), series=kind)
        for arm, (row, entries, excluded) in arms.items():
            for level in entries:
                levels.append(dict(**ident, arm=arm, tag=row["tag"], **excluded, **level))
        if not all(name in arms for name in ARMS):
            continue
        stock, packed = (arms[name][0] for name in ARMS)
        pair = ident.copy()
        for key in ("tag", "accepted", "considered", "setup_ms", "eligible_pages", "changed_pages",
                    "eligible_vertices", "all_vertices", "eligible_pct", "potential_bytes", "fps", "low",
                    "p50", "p95", "p99", "maximum", "wall_ms", "cpu", "physics", "view", "gpu", "gpu_mean",
                    "gpu_p95", "gpu_vertex", "gpu_fragment", "gpu_compute", "gpu_frames", "gpu_vertex_frames",
                    "gpu_fragment_frames", "gpu_compute_frames", "prim", "shadow", "draws", "rss", "vram", "buffer_mem"):
            if key in stock:
                pair["stock_" + key], pair["packed_" + key] = stock[key], packed[key]
        for key in ("wall_ms", "p50", "p95", "p99", "gpu", "gpu_mean", "gpu_p95", "gpu_vertex",
                    "gpu_fragment", "gpu_compute"):
            if key in stock:
                pair["saved_" + key] = stock[key] - packed[key] if gpu.comparable(stock, packed, key) else None
        pairs.append(pair)
    if levels:
        gpu.atomic(out / "levels.csv", levels)
    if pairs:
        gpu.atomic(out / "pairs.csv", pairs)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("series", type=gpu.task_name)
    parser.add_argument("--cases", nargs="+", type=case, default=[case("air/1500/71")])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--trace", action="store_true", help="separate Metal System Trace pair")
    mode.add_argument("--visual", action="store_true", help="six same-pose PNGs following a stock run")
    mode.add_argument("--release-pack", action="store_true", help="release this signed diagnostic app only")
    parser.add_argument("--reuse", action="store_true", help="recheck all inputs, signed app and raw files")
    args = parser.parse_args()
    if args.series.startswith("run-") or args.series in ("A", "B") or len(set(args.cases)) != len(args.cases):
        parser.error("Choose a local name and distinct cases")
    if args.release_pack and args.reuse:
        parser.error("Use --release-pack by itself")
    gpu.supervise("high81", gpu.reservation(args) + (150_000_000 if args.visual else 0))
    folder, out = gpu.checked(gpu.BASE / args.series), gpu.checked(gpu.RESULTS / args.series)
    kind = "metal" if args.trace else "live"
    arms = ("visual",) if args.visual else ARMS
    records = {}
    with gpu.Workspace().task_lock("stage8"), diagnostic(records):
        if args.release_pack:
            meta = json.loads(gpu.checked(out / "pack.json").read_text())
            if HERE.name not in meta["inputs"]["driver"]:
                raise ValueError("This pack does not belong to the packing trial")
            return gpu.release_pack(folder, out)
        print("Results:", out, flush=True)
        saved = gpu.prepare(folder, out, args.reuse)
        for arm in (*ARMS, "visual"):
            branch = gpu.checked(out / arm)
            if gpu.checked(branch / "windows.json").exists():
                gpu.measure(folder, branch, saved, [])
        report(out, records)
        for spec in args.cases:
            for arm in (reversed(arms) if spec[-1] == 83 else arms):
                if arm in records.get((spec, kind), {}):
                    print("REUSED", spec, kind, arm, flush=True)
                    continue
                branch = gpu.checked(out / arm)
                gpu.checked(branch / gpu.LABEL).mkdir(parents=True, exist_ok=True)
                os.environ[MODE] = arm
                print("PACK", arm, flush=True)
                gpu.measure(folder, branch, saved, [(spec, kind, "full", [])])
                report(out, records)
                row = records[spec, kind][arm][0]
                print("Eligible final page vertices (%)", round(row["eligible_pct"], 3), flush=True)
        print("Verified", kind, arms, "in", out, flush=True)


if __name__ == "__main__":
    main()

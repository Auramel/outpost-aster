"""Paired High material trials, only in a disposable Release fixture.

python3 -B scripts/oa_workspace.py run --task high81 --expect-gb 4 -- \
 python3.13 -B tests/stage81_gpu_variant.py orm81 --cases air/1500/71 air/1500/83
python3.13 -B tests/stage81_gpu_variant.py orm81 --reuse --trace --cases air/1500/71
python3.13 -B tests/stage81_gpu_variant.py orm81 --release-pack

One signed diagnostic app with serial stock, packed, direct windows. A stock
control is always included. The second seed reverses the order. The stock
material uses the original resource-identity check. Packed also accepts
distinct, byte-identical textures. Direct uses the same certificate and
specializes only the affected shaders to remove the unused sampler.

The experiment compares the uploaded textures once per pair at setup, in
every arm and outside all timed windows. This readback is diagnostic only.
Shipping would need a certificate at asset import, plus visual checks.
"""
import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
from unittest.mock import patch

import stage81_gpu as gpu

ARMS = ("stock", "packed", "direct")
MODE = "ASTER_GPU81_ORM"
HERE = Path(__file__).resolve()

# The existing GLB import can allocate two separate textures for the same
# embedded ORM content. Comparing object identity misses those equal pairs.
# Compare the actual runtime image data, including all compressed mip levels.
# A missing or unequal texture always keeps the original fallback.
CHECK = """
var _orm_arm := OS.get_environment("ASTER_GPU81_ORM")
var _orm_pairs := {}
var _orm_stats := {"materials":0, "identity":0, "equal":0, "fallback":0,
	"packed":0, "direct":0, "tested":0, "bytes":0, "readback_us":0}

func _orm_same(a: Texture2D, b: Texture2D) -> bool:
	if a == null or b == null:
		return false
	if a == b:
		return true
	if not (a is PortableCompressedTexture2D and b is PortableCompressedTexture2D):
		return false
	var key := [a, b]
	if not _orm_pairs.has(key):
		var start := Time.get_ticks_usec()
		var x := a.get_image()
		var y := b.get_image()
		var equal := false
		if x != null and y != null and not x.is_empty() and not y.is_empty() and x.get_size() == y.get_size() and x.get_format() == y.get_format() and x.get_mipmap_count() == y.get_mipmap_count():
			var first := x.get_data()
			var second := y.get_data()
			equal = not first.is_empty() and first == second
			_orm_stats.bytes += first.size() + second.size()
		_orm_pairs[key] = equal
		_orm_stats.tested += 1
		_orm_stats.readback_us += Time.get_ticks_usec() - start
	return _orm_pairs[key]

func _orm_bind(material: ShaderMaterial, source: StandardMaterial3D) -> bool:
	var same := _orm_same(source.roughness_texture, source.ao_texture)
	var identity := source.ao_texture != null and source.ao_texture == source.roughness_texture
	_orm_stats.materials += 1
	if identity:
		_orm_stats.identity += 1
	elif same:
		_orm_stats.equal += 1
	else:
		_orm_stats.fallback += 1
	if same and _orm_arm == "direct":
		material.shader = ORM_SHELL if material.shader == SHELL else ORM_JOINT
		_orm_stats.direct += 1
		return true
	var use_packed := identity or (_orm_arm == "packed" and same)
	_orm_stats.packed += int(use_packed)
	return use_packed

func _orm_report() -> void:
	_orm_stats.arm = _orm_arm
	print("GPU81_ORM ", JSON.stringify(_orm_stats))
	_orm_pairs.clear()
"""


def guard(project):
    lease = gpu.checked(Path(os.environ["OA_TASK_DIR"]))
    if lease.parent != gpu.BASE or not gpu.checked(project).is_relative_to(lease):
        raise ValueError("Only a disposable high81 workspace is allowed")


def specialize(project):
    guard(project)
    scripts = gpu.checked(project / "scripts")
    source = (scripts / "swarm_finish.gdshaderinc").read_text()
    include = '#include "res://scripts/swarm_finish.gdshaderinc"'
    # Leave all operations on the normal basis, thermal response, paint and
    # roughness/metallic/specular channels unchanged. No vertex stage added.
    for before, after in (
            ("uniform sampler2D occlusion : filter_linear_mipmap, repeat_enable;\n", ""),
            ("uniform bool packed_ao;\n", ""),
            ("AO = packed_ao ? orm.r : texture(occlusion, UV).r;", "AO = orm.r;")):
        if source.count(before) != 1:
            raise ValueError(f"Check shader specialization near {before!r}")
        source = source.replace(before, after)
    declarations = ""
    for name in ("shell", "joint", "hot_shell", "hot_joint"):
        path = gpu.checked(project / f"orm81_{name}.gdshader")
        original = (scripts / f"swarm_{name}.gdshader").read_text()
        if path.exists() or original.count(include) != 1:
            raise ValueError(path)
        path.write_text(original.replace(include, source))
        declarations += f'const ORM_{name.upper()} := preload("res://{path.name}")\n'
    bind = "func _finish(material: ShaderMaterial, source: StandardMaterial3D) -> void:"
    original = "source.ao_texture != null and source.ao_texture == source.roughness_texture"
    hot = "\t\telif surface.shader == SHELL or surface.shader == HOT_SHELL:"
    marker = "\treturn _cluster(16., true)"
    gpu.gm.inject(gpu.checked(scripts / "swarm_march_view.gd"), [
        ("var _batches:", declarations + "var _batches:"),
        ('material.set_shader_parameter("packed_ao", ' + original + ')',
         'material.set_shader_parameter("packed_ao", orm_packed)'),
        (bind, bind + """
	var orm_packed := false
	if material.shader == SHELL or material.shader == JOINT:
		orm_packed = _orm_bind(material, source)"""),
        ("if material.shader != FAN and material.shader != MEMBRANE:",
         "if material.shader not in [FAN, MEMBRANE, ORM_SHELL, ORM_JOINT]:"),
        ("key[1].shader == JOINT", "key[1].shader in [JOINT, ORM_JOINT]"),
        ("key[1].shader == SHELL", "key[1].shader in [SHELL, ORM_SHELL]"),
        (hot, """		elif surface.shader in [ORM_SHELL, ORM_HOT_SHELL]:
			surface.shader = ORM_HOT_SHELL if material else ORM_SHELL
		elif surface.shader in [ORM_JOINT, ORM_HOT_JOINT]:
			surface.shader = ORM_HOT_JOINT if material else ORM_JOINT
""" + hot),
        (marker, "\t_orm_report()\n" + marker),
    ], CHECK)


def verify(record, arm):
    """Reject inactive changes and partial logs instead of crediting a placebo."""
    fields = ("identity", "equal", "fallback", "materials", "packed", "direct", "tested", "bytes", "readback_us")
    if (arm not in ARMS or record["arm"] != arm or
            any(type(record[k]) != int or record[k] < 0 for k in fields)):
        raise ValueError(f"Incorrect ORM diagnostic record for {arm}: {record}")
    known = record["identity"] + record["equal"]
    packed = {"stock": record["identity"], "packed": known, "direct": 0}
    if (record["materials"] != known + record["fallback"] or record["packed"] != packed[arm] or
            record["direct"] != (known if arm == "direct" else 0) or
            (record["equal"] and not (record["tested"] and record["bytes"]))):
        raise ValueError(f"Incorrect ORM binding count: {record}")
    if (arm == "packed" and not record["equal"]) or (arm == "direct" and not known):
        raise ValueError(f"No eligible material for {arm}: {record}")


def case(text):
    spec = gpu.specification(text)
    if spec[0] != "high" or spec[1] not in ("ground", "air"):
        raise ValueError("Use High ground or air on a fixed camera")
    return spec


@contextmanager
def diagnostic():
    # Keep stage81_gpu's unchanged export, launcher, metering, signatures,
    # RAW_US, CPU, combat, G15 and Metal checks. Extend the snapshot of
    # inputs and the window validator for this script only.
    inputs, instrument, read = gpu.inputs, gpu.instrument, gpu.read_window
    setups = {}

    def fingerprint():
        result = inputs()
        result["driver"][HERE.name] = gpu.gm.digest(HERE)
        return result

    def probe(project):
        guard(project)
        instrument(project)
        specialize(project)

    def validate(out, tag, task):
        spec, group, variant, sequence = task
        label = "_".join(map(str, spec))
        if (case("/".join(map(str, spec))) != spec or group not in ("live", "metal")
                or variant != "full" or sequence):
            raise ValueError(task)
        row, shots = read(out, tag, task)
        log = gpu.checked(out / gpu.LABEL / tag / label / "battle.log").read_text()
        record = gpu.report.line(log, "GPU81_ORM")
        verify(record, out.name)
        row.update({"orm_" + k: v for k, v in record.items()})
        # Cross-arm checks must also run before gpu.measure commits a new
        # receipt. Reversed pairs can reach this point before stock exists.
        fixed = ("machine", "eye", "fov", "far", "opening", "guns_initial", "storm", "sun",
                 "sun_shadow", "cascades", "shadow_range", "lod", "texture_bias", "film",
                 "orm_tested", "orm_bytes", "orm_materials", "orm_identity", "orm_equal", "orm_fallback")
        control = setups.setdefault((spec, group), row)
        changed = [key for key in fixed if control[key] != row[key]]
        if changed:
            raise ValueError(f"Unpaired {spec} {out.name}: {changed}")
        return row, shots

    with (patch.object(gpu, "inputs", fingerprint), patch.object(gpu, "instrument", probe),
          patch.object(gpu, "read_window", validate)):
        yield


def report(out):
    by_case = {}
    for arm in ARMS:
        branch = gpu.checked(out / arm)
        manifest = gpu.checked(branch / "windows.json")
        if not manifest.exists():
            continue
        for ident, entry in json.loads(manifest.read_text()).items():
            spec, kind, variant, sequence = json.loads(ident)
            task = (tuple(spec), kind, variant, sequence)
            tag = entry["tag"]
            row, _ = gpu.read_window(branch, tag, task)
            if gpu.window_hashes(branch / gpu.LABEL / tag) != entry["hashes"]:
                raise ValueError(f"Modified raw window in {arm}: {tag}")
            by_case.setdefault((tuple(spec), kind), {})[arm] = row
    pairs = []
    for (spec, kind), variants in by_case.items():
        control = variants.get("stock")
        if not control:
            continue  # An interrupted reversed pair remains in its raw manifest.
        for arm, trial in variants.items():
            if arm == "stock":
                continue
            pair = dict(zip(("quality", "case", "n", "key"), spec))
            pair.update(series=kind, arm=arm, stock_tag=control["tag"], trial_tag=trial["tag"],
                        orm_equal=trial["orm_equal"], orm_fallback=trial["orm_fallback"])
            for key in ("fps", "low", "p50", "p95", "p99", "maximum", "wall_ms", "cpu", "physics",
                        "gpu", "gpu_mean", "gpu_p95", "gpu_vertex", "gpu_fragment", "gpu_compute",
                        "gpu_frames", "gpu_vertex_frames", "gpu_fragment_frames", "gpu_compute_frames",
                        "prim", "shadow", "draws", "rss", "vram", "texture_mem", "orm_readback_us"):
                if key in control:
                    pair["stock_" + key] = control[key]
                    pair["trial_" + key] = trial[key]
            for key in ("wall_ms", "p50", "p95", "p99", "gpu", "gpu_mean", "gpu_p95", "gpu_vertex",
                        "gpu_fragment", "gpu_compute"):
                if key in control:
                    pair["saved_" + key] = control[key] - trial[key] if gpu.comparable(control, trial, key) else None
            pairs.append(pair)
    if pairs:
        gpu.atomic(out / "pairs.csv", pairs)
    return by_case


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("series", type=gpu.task_name)
    parser.add_argument("--cases", nargs="+", type=case, default=[case("air/1500/71")])
    parser.add_argument("--arms", nargs="+", choices=ARMS, default=ARMS[1:])
    parser.add_argument("--trace", action="store_true", help="record Metal windows separately from live")
    parser.add_argument("--reuse", action="store_true", help="recheck all inputs, signed app and raw files")
    parser.add_argument("--release-pack", action="store_true", help="release this signed diagnostic app only")
    args = parser.parse_args()
    if args.series.startswith("run-") or args.series in ("A", "B"):
        parser.error("Choose a local name for the diagnostic series")
    if len(set(args.cases)) != len(args.cases) or len(set(args.arms)) != len(args.arms):
        parser.error("Duplicate case or arm")
    if args.release_pack and (args.trace or args.reuse):
        parser.error("Use --release-pack by itself")
    gpu.supervise("high81", gpu.reservation(args))
    folder, out = gpu.checked(gpu.BASE / args.series), gpu.checked(gpu.RESULTS / args.series)
    kind = "metal" if args.trace else "live"
    arms = ["stock", *(arm for arm in args.arms if arm != "stock")]
    with gpu.Workspace().task_lock("stage8"), diagnostic():
        if args.release_pack:
            meta = json.loads(gpu.checked(out / "pack.json").read_text())
            if HERE.name not in meta["inputs"]["driver"]:
                raise ValueError("This pack does not belong to the ORM experiment")
            return gpu.release_pack(folder, out)
        print("Results:", out, flush=True)
        saved = gpu.prepare(folder, out, args.reuse)
        previous = report(out)
        for spec in args.cases:
            for arm in (reversed(arms) if spec[-1] == 83 else arms):
                if arm in previous.get((spec, kind), {}):
                    print("REUSED", spec, kind, arm, flush=True)
                    continue
                branch = gpu.checked(out / arm)
                gpu.checked(branch / gpu.LABEL).mkdir(parents=True, exist_ok=True)
                print("ORM", arm, flush=True)
                os.environ[MODE] = arm
                gpu.measure(folder, branch, saved, [(spec, kind, "full", [])])
                previous = report(out)
        print("Verified pairs in", out, flush=True)


if __name__ == "__main__":
    main()

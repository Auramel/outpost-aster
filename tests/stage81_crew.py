"""Isolated stage 8.1 CPU breakdown and matched visibility probes.

From the project root (macOS, existing local Godot, godot-cpp and exports):
  python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb .02 -- python3.13 -B tests/stage81_crew.py check
  python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb 4.8 -- python3.13 -B tests/stage81_crew.py measure --cases low/air/3000/71 low/ground/3000/71 high/inside/0/71 --exercise
  python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb 6.5 -- python3.13 -B tests/stage81_crew.py measure --cases high/inside/0/71 high/air/3000/71 --modes render no_body no_weapon --metal
  python3.13 -B scripts/oa_workspace.py run --task garrison81 --expect-gb 4.8 -- python3.13 -B tests/stage81_crew.py measure --cases high/open/0/71 --landing --modes render no_ship

Use a separate run for normal G15 timings. Instrumented clocks include their own
overhead. Child scopes overlap parents. The render pack has no extra clocks.
A visibility cut retains pose, sockets, collision, station leases and shot paths.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import garrison_measure as g15
import stage81_crew_native as native

ROOT = g15.ROOT
STAGE = g15.stage8
RENDER = ("render", "no_body", "no_weapon", "no_ship", "no_mesh")
SCRIPTS = ("garrison_director", "garrison_combat", "garrison_gait", "garrison_routes",
           "garrison_transport", "garrison_view", "ballistics", "swarm_routes", "swarm_roles")
TIMES = (
    "retire_view", "transport", "spawn", "observe", "stock_snapshot", "roof",
    "move_still", "move_walking", "issue", "heal", "prepare", "repair", "mount_aim",
    "track", "clear_fire", "view_select", "weapon", "pose", "body", "hands", "foot_support",
    "ship_visual", "ship_collision_setup", "ship_passage", "ship_dispatch",
    "roles_snapshot", "melee_snapshot", "crew_round", "crew_trace", "crew_brass",
)
COUNTS = (
    "slides", "stationary_slides", "still_moved", "still_airborne", "test_person",
    "test_edge", "lift", "in_view", "offscreen_pose", "close_pose", "ship_pad_check",
    "ship_inbound", "ship_unloading", "ship_outbound",
)
# Primary phases are the director's own clocks, divided by its accepted tick
# count. Everything else is a nested interval or has an explicit outside owner.
PHASES = ("observe_and_transport", "orders", "apply", "combat", "presentation")
CONST = 'const Probe81 := preload("res://stage81_crew_probe.gd")\n'
PROBE = """
extends RefCounted

static var mode := OS.get_environment("ASTER_CREW81")
static var geometry := {}
static var population := PackedInt64Array([0,0,0])
static var elapsed := PackedInt64Array(@ZERO@)
static var calls := PackedInt64Array(@ZERO@)
static var maximum := PackedInt64Array(@ZERO@)

static func add(index: int, start: int) -> void:
	var duration := Time.get_ticks_usec() - start
	calls[index] += 1
	elapsed[index] += duration
	maximum[index] = maxi(maximum[index], duration)


# Change render layers and shadow participation only. Hiding an ancestor
# would change the logic of muzzle(), contact IK and weapon handling.
static func meshes(root: Node, category: String) -> void:
	if not root or mode == "timing":
		return
	if not geometry.has(category):
		geometry[category] = [0,0,0]
	var selected := mode == "no_mesh" or mode == "no_" + category
	for item: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		if not item.mesh:
			continue
		geometry[category][0] += 1
		geometry[category][1] += item.mesh.get_surface_count()
		if selected:
			item.layers = 0
			item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			geometry[category][2] += 1


static func begin(staff: Node) -> void:
	elapsed.fill(0)
	calls.fill(0)
	maximum.fill(0)
	population.fill(0)
	staff.cpu.fill(0)
	staff.combat.target_calls = 0
	staff.combat.target_us = 0
	if mode == "timing":
		staff.brain.call(&"crew81_pull")


static func census(people: int, losses: int, duration: int) -> void:
	population[0] += people
	if not losses:
		population[1] += 1
		population[2] += duration


static func finish(staff: Node) -> Dictionary:
	return {
		"mode":mode, "staff":OS.get_environment("ASTER_CREW"), "geometry":geometry.duplicate(true),
		"population":Array(population), "landing":OS.get_environment("ASTER_CREW81_LANDING") == "1",
		"director":Array(staff.cpu), "target_calls":staff.combat.target_calls, "target_us":staff.combat.target_us,
		"calls":Array(calls), "elapsed":Array(elapsed), "maximum":Array(maximum),
		"native":Array(staff.brain.call(&"crew81_pull")) if mode == "timing" else []
	}
"""


def index(name):
    return (TIMES + COUNTS).index(name)


def start(name):
    return f"var _start_{name} := Time.get_ticks_usec()"


def stop(name, select=None):
    key = index(name) if select is None else select
    return f"Probe81.add({key}, _start_{name})"


def count(name):
    return f"Probe81.calls[{index(name)}] += 1"


def span(name, code, depth=1):
    indent = "\t" * depth
    return code, start(name) + "\n" + indent + code + "\n" + indent + stop(name)


def before(anchor, code, depth=1):
    return anchor, code + "\n" + "\t"*depth + anchor


def after(anchor, code, depth=1):
    return anchor, anchor + "\n" + "\t"*depth + code


def edit(project, name, changes):
    path = project / "scripts" / (name + ".gd")
    extends, = [line for line in path.read_text().splitlines() if line.startswith("extends ")]
    g15.inject(path, [(extends, extends + "\n" + CONST), *changes])


def director(project):
    edit(project, "garrison_director", [
        ('_profile = "--garrison-profile" in options', '_profile = true'),
        after("cpu[6] = maxi(cpu[6],end-start)", "Probe81.census(active,losses,end-start)", 2),
        span("retire_view", "_retire_views(delta)"),
        before("var arrived := transport.advance(brain, delta)", start("transport"), 2),
        after("arrivals += 1", stop("transport"), 2),
        span("spawn", "_spawn(i, Routes.threshold(Transport.PAD,lane), false)", 5),
        span("observe", "_observe(delta, game.daylight.storm_active())"),
        before("_stock_revision = store.stock_revision", start("stock_snapshot"), 2),
        after("_available[k] = int(store.stock(k) > 0)", stop("stock_snapshot"), 2),
        span("roof", "m.covered = Weather.roof_at(body, 1.58)", 4),
        ("routes.move(body, next, speed, dt)", "\n\t".join([
            start("move_still"), "routes.move(body, next, speed, dt)",
            stop("move_still", f"{index('move_still')} if speed == 0. else {index('move_walking')}")])),
        span("issue", "issue(m.id, m.version)", 4),
        span("heal", "m.hp = minf(game.balance.player_hp, m.hp + game.balance.hospital_heal_rate*factor*dt)", 4),
    ])
    edit(project, "garrison_routes", [
        before("_travel(body,target,delta)", count("lift"), 2),
        before("if not motion.is_zero_approx() and body.test_move(", "if not motion.is_zero_approx():\n\t\t" + count("test_person")),
        before("if not body.test_move(pose, Vector3.DOWN * .82,", count("test_edge"), 2),
        after("body.move_and_slide()", count("slides") + """
	if speed == 0.:
		""" + count("stationary_slides") + """
		if at != body.global_position:
			""" + count("still_moved") + """
		if not body.is_on_floor():
			""" + count("still_airborne")),
    ])
    edit(project, "garrison_combat", [
        ('_profile = "--garrison-profile" in OS.get_cmdline_user_args()', '_profile = true'),
        before("var armed := false", start("prepare")),
        before("var trial: Node = _game.assault.battle_trial", stop("prepare")),
        span("repair", "_service(m, a, delta)", 3),
        span("track", "_track(roster[i], a, pool, points[2*i], points[2*i+1], delta)", 3),
        ("if not a.gun.crew_aim(a.heading, m.body):", "\n\t\t".join([
            start("mount_aim"), "var _aimed81 := a.gun.crew_aim(a.heading, m.body)",
            stop("mount_aim"), "if not _aimed81:"])),
        ("if not _clear(a, eye, origin, center, origin + direction * distance):", "\n\t".join([
            start("clear_fire"), "var _safe81 := _clear(a, eye, origin, center, origin + direction * distance)",
            stop("clear_fire"), "if not _safe81:"])),
    ])


def presentation(project):
    edit(project, "garrison_view", [
        span("view_select", "var interval := _interval()"),
        after(stop("view_select"), "if _in_frame:\n\t\t" + count("in_view")),
        span("weapon", "weapon.present(activity,local,phase,rig._pace,wave,1.-exp(-_elapsed*17.),lift)", 3),
        before("var dt := _elapsed", start("pose")),
        after("var close := _in_frame and pixels > 165.", "if close:\n\t\t" + count("close_pose") +
              "\n\telif not _in_frame:\n\t\t" + count("offscreen_pose")),
        span("body", "rig.solve(_body,activity,look_at_world,_clock,dt,close,ready,weapon if at_gun else null,rest_pitch)"),
        before("for i in 2:\n\t\t_gesture", start("hands")),
        after("_gesture(i,activity,look_at_world,detail)", stop("hands") + "\n\t" + stop("pose")),
    ])
    edit(project, "garrison_gait", [
        span("foot_support", "ground = _support(body,at,index,_pose_delta)", 3),
    ])
    edit(project, "garrison_transport", [
        span("ship_visual", "preview(smoothstep(.52,.78,state.y),_open)"),
        after("if not _shell:", start("ship_collision_setup"), 4),
        before("_shell.collision_layer = AsterArt.OPERATOR_BARRIER", "\t" + stop("ship_collision_setup"), 3),
        span("ship_passage", "passage_free = get_world_3d().direct_space_state.intersect_shape(_passage,1).is_empty()", 2),
        span("ship_dispatch", "var state: Vector3 = brain.transport(elapsed,clear)"),
        before("if not space.intersect_shape(query,1).is_empty():", count("ship_pad_check"), 2),
        after("phase = int(state.x) as State", "if phase != State.DOCKED:\n\t\tProbe81.calls[%d + int(phase) - 1] += 1" % index("ship_inbound")),
    ])


def interactions(project):
    # These are outside garrison.tick(). Measure only crew-owned rounds and
    # casings. Leave the regular scene's direct and native hit logic intact.
    edit(project, "ballistics", [
        before("var rocket := bullet.projectile == Projectile.ROCKET\n\t\tvar mask :=",
               "var _start_crew_round := Time.get_ticks_usec() if bullet.crew else 0", 2),
        before("hit = trace(world, bullet.position, endpoint, mask, bullet.projectile == Projectile.BULLET)",
               "var _start_crew_trace := Time.get_ticks_usec() if bullet.crew else 0", 3),
        after("hit = trace(world, bullet.position, endpoint, mask, bullet.projectile == Projectile.BULLET)",
              "if _start_crew_trace:\n\t\t\t\t" + stop("crew_trace"), 3),
        before("\n\t_case_time += delta", "\t\tif _start_crew_round:\n\t\t\t" + stop("crew_round"), 0),
        ("if _advance_brass(casing, previous_y, delta):", "\n\t\t\t\t".join([
            "var _start_crew_brass := Time.get_ticks_usec() if casing.kind == CaseKind.CREW else 0",
            "var _spent81 := _advance_brass(casing, previous_y, delta)",
            "if _start_crew_brass:\n\t\t\t\t\t" + stop("crew_brass"), "if _spent81:"])),
    ])
    edit(project, "swarm_roles", [
        before("if is_instance_valid(_game.garrison):", start("roles_snapshot")),
        before("_pool.role_world(_ids, _snapshot)", stop("roles_snapshot")),
    ])
    edit(project, "swarm_routes", [
        before("if is_instance_valid(game.garrison):", start("melee_snapshot")),
        before("var crew := targets.size() - fixed - robots", stop("melee_snapshot")),
    ])


def exercise_driver(project):
    """Reuse the authored G01–14 stimuli, exact checks and shutdown in Release."""
    for name in ("garrison_live.gd", "match_teardown.gd"):
        shutil.copyfile(ROOT / "tests" / name, project / name)
    script = project / "garrison_live.gd"
    # The release template hosts a Node rather than an external SceneTree.
    g15.inject(script, [
        ("extends SceneTree", "extends Node\n" + CONST),
        ("func _initialize()", "func _ready()"),
        ('preload("res://tests/match_teardown.gd")', 'preload("res://match_teardown.gd")'),
        ("root.add_child(game)", "get_tree().root.add_child(game)"),
        ("current_scene = game", "get_tree().current_scene = game"),
        ("await physics_frame", "await get_tree().physics_frame"),
        ("root.get_texture()", "get_tree().root.get_texture()"),
        ("Close.finish(self,game)", "Close.finish(get_tree(),game)"),
        ('if "--garrison-one" in args:', 'Probe81.begin(staff)\n\tif "--garrison-one" in args:'),
        before("failures += await Close.finish", 'print("CREW81 ",JSON.stringify(Probe81.finish(staff)))'),
        ('AsterSettings.config_path = args[args.find("--settings-file")+1]', '''AsterSettings.config_path = args[args.find("--settings-file")+1]
	var root := get_tree().root
	AsterSettings.graphics_quality = AsterGraphics.Quality.LOW
	AsterSettings.graphics_overrides.clear()
	AsterSettings.vsync = false
	await AsterDisplay.apply(root, AsterDisplay.Mode.FULLSCREEN, Vector2i(3440,1440))
	root.content_scale_size = Vector2i(3440,1440)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)'''),
    ], """
func quit(status: int) -> void:
	get_tree().quit(status)
""")
    g15.inject(project / "drive.gd", [after("add_child(meter)", '''if "--crew81-exercise" in OS.get_cmdline_user_args():
		add_child(load("res://garrison_live.gd").new())
		return''')])


def patch(project, timing=True, exercise=False):
    """Apply AFTER garrison_measure.instrument, in the integrated temporary project only."""
    project = Path(project).absolute()
    if project.resolve() != project or not project.is_relative_to(ROOT / ".tools/tmp"):
        raise ValueError("Expected a temporary release probe")
    names = ["stage8_meter.gd", "drive.gd"] + ["scripts/" + name + ".gd" for name in SCRIPTS]
    if any((project / f).resolve() != project / f for f in names):
        raise ValueError("Refusing redirected sources")
    meter = project / "stage8_meter.gd"
    if "func _crew_edge()" not in meter.read_text():
        raise ValueError("Missing G15 instrument")
    zero = json.dumps([0]*(len(TIMES)+len(COUNTS)))
    with (project / "stage81_crew_probe.gd").open("x") as stream:
        stream.write(PROBE.replace("@ZERO@", zero))
    g15.inject(meter, [
        ("extends Node", "extends Node\n" + CONST + "var _report81 := {}\n"),
        after("_crew_live = edges.size() == 1", """if _crew_live:
		Probe81.begin(_crew_staff)
	else:
		_report81 = Probe81.finish(_crew_staff)"""),
        after("func _exit_tree() -> void:", """if not _report81.is_empty():
		print("CREW81 ", JSON.stringify(_report81))"""),
    ])
    # A separate diagnostic fixture. Take the baseline ledger before the
    # scripted casualties so all three empty slots are audited normally.
    g15.inject(project / "scripts/game.gd", [
        before("garrison.setup(self,", '''if OS.get_environment("ASTER_CREW81_LANDING") == "1":
			balance.garrison_replacement_delay = 4.''', 2)
    ])
    g15.inject(project / "stage8_idle.gd", [
        after("meter.crew_prepare(game)", '''if OS.get_environment("ASTER_CREW81_LANDING") == "1":
		for slot in [3,9,13]:
			game.garrison.hit(game.garrison.roster[slot].id,1000.,INF)
		var pad_camera := Camera3D.new()
		game.add_child(pad_camera)
		pad_camera.fov = 66.
		pad_camera.global_position = Vector3(4.01,8.8,2.38)
		pad_camera.look_at(Vector3(8.35,8.48,-4.55))
		pad_camera.make_current()''')
    ])
    view = project / "scripts/garrison_view.gd"
    ship = project / "scripts/garrison_transport.gd"
    g15.inject(view, [
        after("rig.bind(body,slot)", 'Probe81.meshes(rig.model,"body")'),
        after("weapon.bind(game,slot)", 'Probe81.meshes(weapon,"weapon")', 2),
    ])
    g15.inject(ship, [
        after('_skids = _rig.find_child("Skids",true,false) as Node3D', 'Probe81.meshes(_rig,"ship")')
    ])
    if timing:
        director(project)
        presentation(project)
        interactions(project)
        if exercise:
            exercise_driver(project)
    else:
        for name in ("garrison_view", "garrison_transport"):
            edit(project, name, [])


def instrument(project, timing=True, exercise=False):
    """Standalone B-package callback for release_probe.build."""
    g15.instrument(project)
    patch(project, timing=timing, exercise=exercise)
    if timing:
        native.compile_release(project)


def summary(log, *, exercise=False):
    data = g15.stage8_report.line(log, "CREW81")
    mode, variant = data["mode"], data["staff"]
    if mode not in ("timing", *RENDER) or variant not in ("B15", "B19", "Bsim"):
        raise ValueError("Unknown diagnostic variant")
    out = dict(mode=mode, staff=variant, geometry=data["geometry"], landing=data["landing"])
    geometry = ("body", "weapon", "ship") if data["landing"] else ("body", "weapon")
    for kind in geometry if mode != "timing" else ():
        mesh, surfaces, hidden = data["geometry"].get(kind, [0,0,0])
        if (variant != "Bsim" and not mesh) or hidden != (mesh if mode in ("no_mesh", "no_"+kind) else 0):
            raise ValueError(f"Geometry cut was not applied for {kind}")
    if mode != "timing":
        if data["native"] or any(data["director"]) or any(data["calls"]):
            raise ValueError("Clocks enabled during geometry comparison")
        return out
    steps, *phases, peak = data["director"]
    if steps <= 0 or len(phases) != len(PHASES) or (not exercise and steps != 960):
        raise ValueError(f"Unexpected director clock {steps}")
    people, preloss, preloss_us = data["population"]
    if not (0 <= preloss <= steps and preloss*g15.STAFF[variant] <= people <= steps*g15.STAFF[variant]
            and 0 <= preloss_us <= sum(phases)):
        raise ValueError("Invalid director census")
    out.update(steps=steps, max_director_us=peak, person_steps=people, mean_staff_at_director_exit=people/steps,
               preloss_steps=preloss, preloss_director_us_per_step=preloss_us/preloss if preloss else None)
    parts = {}
    counts = {}

    def record(name, amount, us, maximum=None):
        if amount < 0 or us < 0 or (amount == 0 and us):
            raise ValueError(f"Invalid {name} clock")
        parts[name] = dict(calls=amount, us=us, us_per_step=us/steps,
                           us_per_call=us/amount if amount else None)
        if maximum is not None:
            parts[name]["max_us"] = maximum

    record("director", steps, sum(phases), peak)
    for name, value in zip(PHASES, phases, strict=True):
        record(name, steps, value)
    record("target_call", data["target_calls"], data["target_us"])
    for key, amount, us, maximum in zip(TIMES+COUNTS, data["calls"], data["elapsed"], data["maximum"], strict=True):
        if key in TIMES:
            record(key, amount, us, maximum)
        else:
            counts[key] = amount
    values = data["native"]
    for key, amount, ns in zip(native.TIMES+native.COUNTS, values[::2], values[1::2], strict=True):
        if key in native.TIMES:
            record("cpp_" + key, amount, ns/1000)
        else:
            counts["cpp_" + key] = amount
    if (parts["cpp_brain"]["calls"] != steps or parts["cpp_plan"]["calls"] != steps
            or parts["cpp_targets"]["calls"] != data["target_calls"]):
        raise ValueError("Native clocks do not span the same steps as the director")
    if exercise and (not counts["ship_unloading"] or not all(parts[key]["calls"] for key in
            ("repair", "issue", "heal", "spawn", "cpp_disembark"))):
        raise ValueError("Missing repair, stock, treatment or transport events")
    out.update(times=parts, counts=counts)
    return out


def check(work, cpp=False):
    """Patch just the relevant source files. No Godot, export or compilation."""
    report = {}
    for timing in (True, False):
        name = "timing" if timing else "render"
        project = work / name
        (project / "scripts").mkdir(parents=True)
        for f in (*SCRIPTS, "game", "supply", "swarm_battle", "swarm_march", "swarm_runtime"):
            script = "scripts/" + f + ".gd"
            shutil.copyfile(ROOT / script, project / script)
        shutil.copyfile(ROOT / "tests/horde_field.gd", project / "horde_field.gd")
        (project / "drive.gd").write_text("extends Node\nfunc _ready() -> void:\n\tvar driver: Node\n")
        g15.instrument(project)
        patch(project, timing=timing, exercise=timing)
        if timing:
            (project / "native/src").mkdir(parents=True)
            for path in (ROOT / "native/src").iterdir():
                if path.name in native.FILES or (cpp and path.suffix == ".h"):
                    shutil.copyfile(path, project / "native/src" / path.name)
            native.patch(project)
            if cpp:
                subprocess.run(native.compiler(project) + ["-fsyntax-only"], check=True)
        all_text = "\n".join(f.read_text() for f in project.rglob("*.gd"))
        if any((f"_start_{key}" in all_text) != timing for key in TIMES if key != "move_walking"):
            raise ValueError("Clock mismatch in " + name)
        for line in all_text.splitlines():
            if "Probe81.add(" in line and not line.rstrip().endswith(")"):
                raise ValueError("Malformed probe: " + line)
        report[name] = {"files":sum(f.is_file() for f in project.rglob("*")),
                        "bytes":sum(f.stat().st_size for f in project.rglob("*") if f.is_file())}
    # Check the summary reader and reject malformed or partial native clocks.
    zeros = [0]*(len(TIMES)+len(COUNTS))
    ticks = [0]*(2*len(native.TIMES+native.COUNTS))
    ticks[:4] = [960,10000,960,3000]
    fixture = dict(mode="timing", staff="B19", geometry={}, population=[19*960,960,960],
                   director=[960,960,960,960,960,960,5], target_calls=0, target_us=0,
                   native=ticks, elapsed=zeros, calls=zeros, maximum=zeros, landing=False)
    if summary("CREW81 "+json.dumps(fixture))["times"]["director"]["us_per_step"] != 5:
        raise ValueError("Invalid clock normalization")
    ticks[0] -= 1
    try:
        summary("CREW81 "+json.dumps(fixture))
    except ValueError:
        pass
    else:
        raise ValueError("Missing native step was accepted")
    print(json.dumps(report))


def save(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")


def snapshot(trace):
    names = [Path(__file__), Path(native.__file__), ROOT / "tests/garrison_live.gd",
             ROOT / "tests/match_teardown.gd", ROOT / "tests/stage81_series.py",
             *sorted((ROOT / "native/src").glob("*.*"))]
    if trace:
        names.append(ROOT / "tests/stage81_gpu_metal.py")
    return dict(game=g15.fingerprint(ROOT), harness=g15.harness(), engine=g15.digest(Path(g15.probe.ENGINE)),
                head=subprocess.check_output(["git","rev-parse","HEAD"], cwd=ROOT, text=True).strip(),
                cpp=g15.digest(native.LIB), files={str(f.relative_to(ROOT)):g15.digest(f) for f in names})


def run_exercise(exe, folder):
    STAGE.wait_for_idle()
    log = folder / "exercise.log"
    engine = folder / "exercise.engine"
    with log.open("x") as stream:
        subprocess.run([exe, "--fixed-fps", "60", "--log-file", engine, "--disable-vsync", "--",
                        "--automated", "--crew81-exercise", "--native-swarm", "--garrison",
                        "--settings-file", folder / "exercise.cfg"],
                       stdout=stream, stderr=subprocess.STDOUT, check=True, timeout=1000)
    text = log.read_text()
    if any(value in text + engine.read_text() for value in ("ERROR:", "WARNING:", "leaked at exit",
           "still in use at exit", "SCRIPT ERROR", "FAIL ")):
        raise ValueError(f"Exercise failed in {folder}")
    session = g15.stage8_report.line(text, "GARRISON SESSION")
    output = summary(text, exercise=True)
    if (session["failed"] or session["arrivals"] != 3 or session["crew"] != 19
            or session["checks"] < 90 or "failures=0" not in text):
        raise ValueError("Incomplete G01–14 exercise")
    output.update(fixture="garrison_live", fixed_fps=60, session=session)
    save(folder / "exercise.json", output)
    print("G01–14", session["checks"], "checks,", output["steps"], "ticks", flush=True)


def trial(member, mode, label, trace):
    from stage81_series import transient
    quality, case, n, key = label
    marker = f"{quality}_{case}_{n}_{key}"
    field = case in ("mixed", "heavy")
    combat = case in ("air", "ground")
    result = f"{marker}-{case}-field.json" if field else f"{marker}/result.json"
    os.environ["ASTER_CREW81"] = mode
    for attempt in range(3):
        tag = f"{mode}-{marker}-{attempt}"
        root = STAGE.D / member / tag
        if root.exists():
            raise ValueError(root)
        g15.space(STAGE.D, 18 if trace else 6)
        try:
            STAGE.trial(member, tag, quality, case, n, key, trace=trace)
            sample = g15.sample(root / result, member, trace)
            if (sample["quality"], sample["case"], sample["n"], sample["key"]) != label:
                raise ValueError(root)
            if trace:
                from stage81_gpu_metal import summarize
                capture = root / (f"{marker}-{case}-metal" if field else marker)
                g15.verify_trace(capture, sample)
                sample.update(summarize(json.loads((capture / "metal.json").read_text())))
            log = root / (f"{marker}-{case}.log" if field else marker + ("/battle.log" if combat else "/scene.log"))
            detail = summary(log.read_text())
            if (detail["landing"] != (os.environ["ASTER_CREW81_LANDING"] == "1") or
                    detail["landing"] and (sample["staff0"], sample["arrivals"], sample["staff1"]) != (16,3,19)):
                raise ValueError("Unexpected landing manifest")
            if (detail["mode"], detail["staff"]) != (mode, member):
                raise ValueError("Wrong probe mode")
            detail["window"] = {k:v for k,v in sample.items() if not k.startswith("_")}
            if mode == "timing":
                for clock in detail["times"].values():
                    clock["us_per_draw"] = clock["us"]/sample["frames"]
            return detail
        except (ValueError, RuntimeError) as error:
            if attempt == 2 or not transient(root):
                raise
            print("REJECTED", tag, str(error)[:250], flush=True)


def measure(work, dest, args):
    from contextlib import nullcontext
    if args.metal:
        from stage81_gpu_metal import with_channels
    member = args.variant
    os.environ["ASTER_CREW"] = member
    info = snapshot(args.metal)
    save(dest / "source.json", info)
    print("Preserving diagnostics in", dest, flush=True)
    for timing in (True, False):
        modes = [m for m in args.modes if (m == "timing") == timing]
        if not modes:
            continue
        label = "timing" if timing else "geometry"
        results = dest / label
        results.mkdir()
        with tempfile.TemporaryDirectory(dir=work, prefix=label+"-") as directory:
            STAGE.D = Path(directory)
            base = STAGE.D / member
            pack = base / "pack"
            app = pack / "Measure.app"
            STAGE.wait_for_idle()
            try:
                g15.probe.build(pack, lambda p: instrument(p, timing, args.exercise and timing), disposable=True)
                subprocess.run(["codesign", "--verify", "--strict",
                                app / "Contents/Frameworks/libaster.template_release.dylib"], check=True)
                identity = g15.package(app)
                save(results / "pack.json", identity)
                if info != snapshot(args.metal):
                    raise ValueError("Sources changed during export")
                if timing and args.exercise:
                    os.environ["ASTER_CREW81"] = "timing"
                    exe, = (app / "Contents/MacOS").iterdir()
                    run_exercise(exe, results)
                with with_channels() if args.metal else nullcontext():
                    for i, spec in enumerate(args.cases):
                        for mode in (modes if i % 2 == 0 else modes[::-1]):
                            data = trial(member, mode, spec, args.metal)
                            row = data["window"]
                            save(results / (row["tag"] + ".json"), data)
                            print("DIAGNOSTIC", row["tag"], row["fps"], "FPS,", row["seconds"], "seconds",
                                  "director us/step", data.get("times", {}).get("director", {}).get("us_per_step"),
                                  flush=True)
                if identity != g15.package(app) or info != snapshot(args.metal):
                    raise ValueError("Binary, game or harness changed during diagnostics")
                save(results / "complete.json", {"modes":modes,"cases":args.cases,"metal":args.metal})
            finally:
                # The workspace manager removes the pack. Preserve only logs,
                # raw samples and small metadata, including rejected trials.
                for path in base.rglob("*"):
                    if path.is_file() and not path.is_relative_to(app) and path.suffix in (".json",".log",".engine"):
                        target = results / path.relative_to(STAGE.D)
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copyfile(path, target)


def spec(value):
    quality, case, n, key = value.split("/")
    n, key = int(n), int(key)
    idle = case in ("empty", "open", "inside")
    if (quality not in ("low","high") or key not in (71,83,101) or n < 0 or n > 3000 or n % 10
            or (not idle and case not in ("ground","air","mixed","heavy")) or idle != (n == 0)):
        raise ValueError(value)
    return quality, case, n, key


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check").add_argument("--cpp", action="store_true")
    run = commands.add_parser("measure")
    run.add_argument("--cases", nargs="+", type=spec, default=[])
    run.add_argument("--modes", nargs="+", choices=("timing", *RENDER), default=["timing"])
    run.add_argument("--variant", choices=("B19","B15","Bsim"), default="B19")
    run.add_argument("--exercise", action="store_true")
    run.add_argument("--metal", action="store_true")
    run.add_argument("--landing", action="store_true")
    args = parser.parse_args()
    task = os.environ.get("OA_RUN_ID")
    if not task:
        parser.error("Use scripts/oa_workspace.py run --task garrison81 --expect-gb ... --")
    work = Path(os.environ["OA_TASK_DIR"])
    dest = Path(os.environ["OA_RESULTS_DIR"])
    if (work.resolve() != ROOT / ".tools/tmp/garrison81" / ("run-"+task)
            or dest.resolve() != ROOT / ".tools/results/garrison81" / task):
        parser.error("Unexpected task path")
    if args.command == "check":
        check(work, args.cpp)
        return
    if ("no_ship" in args.modes and not args.landing) or (args.landing and
            (args.variant != "B19" or args.exercise or any(case != "open" for _,case,_,_ in args.cases))):
        parser.error("--landing uses open/0 cases with B19. Require --landing for the no_ship cut.")
    os.environ["ASTER_CREW81_LANDING"] = str(int(args.landing))
    if not args.cases and not args.exercise:
        parser.error("Use --cases or --exercise")
    if (len(set(args.modes)) != len(args.modes) or len(set(args.cases)) != len(args.cases)
            or (args.metal and "timing" in args.modes) or (args.variant == "Bsim" and args.modes != ["timing"])
            or (args.exercise and ("timing" not in args.modes or args.variant != "B19"))):
        parser.error("Use distinct cases and modes. Metal is for geometry and the exercise requires timing B19.")
    with g15.measurement_slot(("build",)):
        dest.mkdir(parents=True)
        measure(work, dest, args)


if __name__ == "__main__":
    main()

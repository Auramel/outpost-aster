#!/usr/bin/env python3
"""Build a standalone render_probe with per-frame telemetry, also for --main-pack.

Use the same probe for both packs. Extra options are diagnostic only.
--volley-rest holds the formation still for eight draws before starting the timer.
--volley-warm-quill prepares the first projectile mesh before the staging wait.
--volley-preread requests the nine families before the staging wait.
--with-exit records 70 additional draws on leaving the binoculars (outside FPS).
"""
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = (root/"tests/render_probe.gd").read_text()
target = Path(sys.argv[1]) if len(sys.argv)>1 else root/".tools/tmp/perf02/volley.gd"

def insert(anchor, extra):
    global source
    if source.count(anchor) != 1:
        raise SystemExit("Check render_probe.gd around "+repr(anchor))
    source = source.replace(anchor,extra+anchor)

insert("\tawait create_timer(0.8).timeout\n",'''	_volley = {}
	if "--volley-warm-quill" in args:
		var load_start := Time.get_ticks_usec()
		AsterModels._get_mesh(&"bug_quill")
		_volley["warm_quill_us"] = Time.get_ticks_usec() - load_start
	if "--volley-preread" in args:
		for family in Kind.size():
			AsterFaunaModels.request(family)
''')
insert("\tvar count_by_kind := PackedInt32Array()\n",'''	_volley_begin()
''')
insert("\tif mixed:\n\t\tprint(\"ASTER MIXED",'''	_volley["spawn_us"] = Time.get_ticks_usec() - _origin_us
	node_added.connect(_projectile_part)
''')
insert('\tif "--capture-set" not in args:\n', '''	if "--volley-rest" in args:
		var saved_mode: int = game.process_mode
		game.process_mode = Node.PROCESS_MODE_DISABLED
		for draw in 8:
			await RenderingServer.frame_post_draw
		game.process_mode = saved_mode
	_volley["warmup_us"] = Time.get_ticks_usec() - _origin_us
''')
insert("\tvar since := Time.get_ticks_usec()\n\tvar previous := since\n\twhile previous",'''	_volley["first"] = _volley.rows.size()
''')
insert("\ttimes.sort()\n\tvar result := _summary",'''	_volley["start_us"] = since - _origin_us
	_volley["times_ms"] = Array(times)
''')
insert('\tprint("ASTER RESULT ",JSON.stringify(result))', '''	if "--with-exit" in args:
		_volley["exit_at"] = _volley.rows.size()
		player.set_tool(1)
		for k in 70:
			await RenderingServer.frame_post_draw
		_volley["exit_fov"] = player.eye.fov
		_volley["exit_buffers"] = game.daylight.render_sample.last
	_volley_end()
	result["volley"] = _volley
''')
insert("\t\tif game != null and is_instance_valid(game):",'''		if RenderingServer.frame_post_draw.is_connected(_trace_draw):
			_volley_end()
''')

source += r'''

# Absolute counters except for per-frame stage intervals and projectile costs.
# The first row includes synthetic spawning. The first timed frame can be partial.
var _volley := {}
var _origin_us := 0
var _post_us := 0
var _tick_us := 0
var _process_us := 0
var _pre_us := 0
var _ticks := 0
var _projectile_id := 0
var _projectile_us := 0
var _quills := 0
var _quill_max := 0
var _rocks := 0
var _rock_max := 0
var _monitors: Array[int] = []
var _server_monitors: Array[int] = []

func _volley_begin() -> void:
	var columns := ["at_us","dt_us","ticks","physics_to_process_us","process_to_pre_us","pre_to_post_us",
		"setup_ms","view_cpu_ms","view_gpu_ms","objects","nodes","resources","static_kib","video_kib",
		"active","T1","T2","T3","T4","T5","round_pool","case_pool","blast_cursor","scorches",
		"quills","quill_max_us","rocks","rock_max_us","plate_cached","wound_cached","draws"]
	_monitors.clear()
	for label in ClassDB.class_get_integer_constant_list(&"Performance"):
		if "PIPELINE_COMPILATIONS_" in label:
			columns.append(label.get_slice("PIPELINE_COMPILATIONS_",1))
			_monitors.append(ClassDB.class_get_integer_constant(&"Performance",label))
	_server_monitors.clear()
	if _monitors.is_empty():
		for label in ClassDB.class_get_integer_constant_list(&"RenderingServer"):
			if "PIPELINE_COMPILATIONS_" in label:
				columns.append(label.get_slice("PIPELINE_COMPILATIONS_",1))
				_server_monitors.append(ClassDB.class_get_integer_constant(&"RenderingServer",label))
	_volley["columns"] = columns
	_volley["rows"] = []
	_volley["pipelines_before"] = _pipelines()
	physics_frame.connect(_trace_physics)
	process_frame.connect(_trace_process)
	RenderingServer.frame_pre_draw.connect(_trace_pre)
	RenderingServer.frame_post_draw.connect(_trace_draw)
	_ticks = Engine.get_physics_frames()
	_origin_us = Time.get_ticks_usec()
	_post_us = _origin_us

func _volley_end() -> void:
	physics_frame.disconnect(_trace_physics)
	process_frame.disconnect(_trace_process)
	RenderingServer.frame_pre_draw.disconnect(_trace_pre)
	RenderingServer.frame_post_draw.disconnect(_trace_draw)
	node_added.disconnect(_projectile_part)

func _pipelines() -> Array:
	var values := []
	for monitor in _monitors:
		values.append(int(Performance.get_monitor(monitor)))
	for monitor in _server_monitors:
		values.append(RenderingServer.get_rendering_info(monitor))
	return values

# game adds the projectile immediately before launch. The visual enters the
# tree after mesh acquisition, so this interval includes synchronous loads.
func _projectile_part(node: Node) -> void:
	if node is AsterBugProjectile:
		_projectile_id = node.get_instance_id()
		_projectile_us = Time.get_ticks_usec()
	elif _projectile_id and node is MeshInstance3D and node.get_parent().get_instance_id() == _projectile_id:
		var elapsed := Time.get_ticks_usec() - _projectile_us
		if node.name == &"bug_quill":
			_quills += 1
			_quill_max = maxi(_quill_max,elapsed)
		elif node.name == &"bug_rock":
			_rocks += 1
			_rock_max = maxi(_rock_max,elapsed)
		_projectile_id = 0

func _trace_physics() -> void:
	if not _tick_us:
		_tick_us = Time.get_ticks_usec()

func _trace_process() -> void:
	_process_us = Time.get_ticks_usec()

func _trace_pre() -> void:
	_pre_us = Time.get_ticks_usec()

func _trace_draw() -> void:
	var now := Time.get_ticks_usec()
	var ticks := Engine.get_physics_frames()
	var view := root.get_viewport_rid()
	var row := [now-_origin_us,now-_post_us,ticks-_ticks,
		_process_us-_tick_us if _tick_us and _process_us else -1,
		_pre_us-_process_us if _process_us and _pre_us else -1,now-_pre_us if _pre_us else -1,
		RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_cpu(view),
		RenderingServer.viewport_get_measured_render_time_gpu(view),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)),get_node_count(),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.MEMORY_STATIC)/1024),
		int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)/1024),
		game.assault.enemies.size()]
	row.append_array(_shots())
	row.append_array([game.ballistics._rounds.size()+game.ballistics._free_rounds.size(),
		game.ballistics._cases.size()+game.ballistics._free_cases.size(),
		game.effects._next_blast,game.effects._scorches.size(),_quills,_quill_max,_rocks,_rock_max,
		int(AsterModels._finishes.has("DunePlateEdge")),int(AsterBugFX._wound_mesh != null),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	row.append_array(_pipelines())
	_volley.rows.append(row)
	_post_us = now
	_ticks = ticks
	_tick_us = 0
	_process_us = 0
	_pre_us = 0
	_quills = 0
	_quill_max = 0
	_rocks = 0
	_rock_max = 0
'''
target.parent.mkdir(parents=True,exist_ok=True)
target.write_text(source)
print(target)

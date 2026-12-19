def sync_probe(natural: bytes) -> bytes:
    """Derive a diagnostic control from the untouched natural siege probe."""
    src = natural.decode()
    changes = [
        ("# No upgrades, warmup, manual actions, enemy overrides or pre-filled mobs in either case.",
         "# Diagnostic control only. Normalize allocation-dependent poses and turns in spawn order."),
        ("\tvar started := Engine.get_physics_frames()", """\tvar started := Engine.get_physics_frames()
\tvar spawn_phases := []
\tgame.child_entered_tree.connect(_queue_spawn.bind(int(option("--seed","723")), started, spawn_phases))"""),
        ('\tprint("ASTER RESULT ", JSON.stringify(report))',
         '\treport["spawn_phases"] = spawn_phases\n\tprint("ASTER RESULT ", JSON.stringify(report))'),
    ]
    for before, after in changes:
        if src.count(before) != 1:
            raise ValueError(f"Unexpected natural probe at {before!r}")
        src = src.replace(before, after)
    return (src + """
func _queue_spawn(node: Node, key: int, started: int, records: Array) -> void:
    if node is AsterBug:
        # spawn_enemy adds the child before setup. Read the initialized values after setup.
        _sync_spawn.call_deferred(node, key, Engine.get_physics_frames()-started+1, records)

func _sync_spawn(bug: AsterBug, key: int, tick: int, records: Array) -> void:
    var index := records.size()
    var row := {"index":index, "tick":tick, "kind":bug.kind, "id":str(bug.get_instance_id()),
        "phase":bug._phase, "stride_phase":bug._stride_phase, "sight_left":bug._sight_left}
    # Same spawn-order formula as tests/render_probe.gd.
    bug._phase = float((key+index*17)%37)
    bug._stride_phase = fmod(bug._phase*.27,1.0)
    bug._sight_left = fmod(bug._phase,7.0)*.018
    row["synced_phase"] = bug._phase
    if bug is AsterFlyingBug:
        row["turn_side"] = bug._turn_side
        bug._turn_side = -1.0 if index%2 == 0 else 1.0
        row["synced_turn_side"] = bug._turn_side
    records.append(row)
""".replace("    ", "\t")).encode()

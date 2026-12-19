# A fixed step exactly spans two consecutive physics_frame signals. The CPU
# process clock and Linux high-water RSS are sampled by the external runner.
func _bench_window(fixture: Dictionary, seconds: int, warmup_steps: int) -> void:
    await physics_frame
    for _i in warmup_steps:
        await physics_frame
    var started := Engine.get_physics_frames()
    var mounted := _mount_totals()
    var previous := _shots()
    var actors := {}
    for turret: AsterTurret in game.turrets:
        actors[String(turret.name)] = turret.tuning.type + 1
    for gun: AsterDreadnought in game.dreadnoughts:
        actors[String(gun.name)] = 5
    var start := _bench_state()
    var ticks := seconds * 60
    var elapsed := PackedInt64Array()
    elapsed.resize(ticks)
    var samples := []
    var peak_size: int = game.assault.enemies.size()
    var peak_mix := _bench_units()
    var first_shot := -1
    var previous_storm: bool = game.daylight.storm_active()
    var storm_steps := []
    printerr("ASTER WINDOW START")
    var last := Time.get_ticks_usec()
    for i in ticks:
        await physics_frame
        var now := Time.get_ticks_usec()
        elapsed[i] = now - last
        last = now
        if game.assault.enemies.size() > peak_size:
            peak_size = game.assault.enemies.size()
            peak_mix = _bench_units()
        if first_shot == -1:
            for turret: AsterTurret in game.turrets:
                if turret.shots_fired > mounted.get(String(turret.name), 0):
                    first_shot = i+1
                    break
        if previous_storm != game.daylight.storm_active():
            previous_storm = not previous_storm
            storm_steps.append(i+1)
        if (i+1) % 60 == 0:
            samples.append(_bench_state())
    printerr("ASTER WINDOW END")
    var totals := _mount_totals()
    for name in totals:
        totals[name] -= mounted.get(name, 0)
    var shots := _shots()
    for i in shots.size():
        shots[i] -= previous[i]
    var report := {"fixture":fixture, "start":start, "end":_bench_state(), "samples":samples,
        "actors":actors, "per_mount":totals, "shots":shots, "initial_shots":previous,
        "first_shot_tick":first_shot, "storm_transitions":storm_steps, "peak":peak_size,
        "peak_mix":peak_mix, "lost":game.lost, "seed":int(option("--seed","723")),
        "steps":Engine.get_physics_frames()-started, "step_us":elapsed, "warmup_steps":warmup_steps,
        "headless":DisplayServer.get_name()=="headless", "scale":Engine.time_scale, "hz":Engine.physics_ticks_per_second,
        "quality":AsterSettings.graphics_quality, "kind_order":AsterBug.Kind.keys(), "args":Array(args)}
    print("ASTER RESULT ", JSON.stringify(report))

func _bench_units() -> Array:
    var counts := [0,0,0,0,0,0,0,0,0]
    for bug: AsterBug in game.assault.enemies:
        counts[bug.kind] += 1
    return counts

func _bench_state() -> Dictionary:
    return {"units":_bench_units(),"shots":_shots(),"kills":game.kills,
        "position":str(game.player.global_position),"eye":str(game.player.eye.global_position),
        "time":game.assault.elapsed,"clock":game.daylight.elapsed,"storm":game.daylight.storm_strength,
        "core":game.core.hp, "supply":Array(game.warehouse._stock)}

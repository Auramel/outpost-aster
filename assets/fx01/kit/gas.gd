## Direct adapter to the existing ring. No nodes, tweens, extra timers or particles.
## Slot is an AsterEffects.Fume already reserved by effects.gd, not a new sprite.
extends RefCounted
const Burst = preload("burst.gd")

enum Kind { RIFLE, TURRET, TAIL, PORT }

static func write(slot, kind: Kind, point: Vector3, axis: Vector3, variant: int, aimed: bool, wind := Vector3.ZERO) -> void:
	var size := .19
	var seconds := .175
	var v := axis * 2.45 + Vector3.UP * .24
	var offset := axis * .095
	var alpha := .32
	match kind:
		Kind.TURRET:
			size = .34
			seconds = .205
			v = axis * 3.45 + Vector3.UP * .41
			offset = axis * .14
			alpha = .41
		Kind.TAIL:
			size = .124
			seconds = .40
			v = axis * .28 + Vector3.UP * .58
			offset = axis * .045
			alpha = .24
		Kind.PORT:
			size = .054
			seconds = .118
			v = axis * .84 + Vector3.UP * .38
			offset = axis * .024
			alpha = .18
	if aimed:
		alpha *= .46
		size *= .73
	slot.sprite.global_position = point + offset
	slot.sprite.modulate = Color(.87,.86,.84,0.0)
	slot.sprite.scale = Vector3.ONE * size * .48
	Burst.gas_card(slot.sprite, variant)
	slot.velocity = v + wind.limit_length(1.0) * .32
	slot.size = size
	slot.duration = seconds
	slot.peak = alpha
	slot.age = 0.0
	slot.sprite.show()

static func opacity(progress: float, peak: float) -> float:
	var p := clampf(progress, 0.0, 1.0)
	return smoothstep(0.0, .09, p) * (1.0 - p) * peak

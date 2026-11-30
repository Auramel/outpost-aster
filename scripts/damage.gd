class_name AsterDamage
extends RefCounted

enum Zone { BODY, HEAD, BACK, SIDE, BELLY, LEG, JOINT, TAIL, WING, QUILL, GRIP, SAC }
const MIN_FRACTION := 0.05

static func after_armor(amount: float, armor: float, penetration: float) -> float:
	if amount <= 0.0:
		return 0.0
	var absorbed := maxf(0.0, armor - maxf(0.0, penetration))
	return maxf(amount * MIN_FRACTION, amount - absorbed)

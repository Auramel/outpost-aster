extends RefCounted

# One roll per feed attempt. A stalled action consumes no round and never
# rolls again until it has been serviced, even if the storm has passed.
const PERSONAL := [.0018, .009, .013, .0012, .006]
const STATION := .0011
const TURRET := [.00085, .006, .00042, .004, .011]
const HAND_TIME := [0., .64, 1.72, 3.25]
const MOUNT_TIME := [0., .91, 2.26, 3.90]
const SERVICE := 75.0
var severity := 0
var remaining := 0.
var duration := 0.
var rng := RandomNumberGenerator.new()

func attempt(strength: float, chance: float) -> bool:
	if severity != 0:
		return false
	if strength <= 0. or rng.randf() >= chance * strength * strength:
		return true
	var roll := rng.randf()
	severity = 1 if roll < .63 else 2 if roll < .91 else 3
	return false

func begin(station := false) -> void:
	if severity == 0 or remaining > 0.:
		return
	duration = MOUNT_TIME[severity] if station else HAND_TIME[severity]
	remaining = duration

func cancel() -> void:
	remaining = 0.

func progress() -> float:
	return 1. - remaining / duration if remaining > 0. else 0.

func advance(delta: float) -> bool:
	if remaining <= 0.:
		return false
	remaining = maxf(0., remaining - delta)
	if remaining > 0.:
		return false
	severity = 0
	return true

func label() -> String:
	return "УСТРАНЕНИЕ КЛИНА" if remaining > 0. else "%s · УСТРАНИТЬ КЛИН" % AsterSettings.binding_name(&"reload")

# A shared remaining workload allows a technician to finish the operator's
# interrupted service. Only the transition to zero clears the fault.
var work := 0.
var marker: Label3D
var terminal: CollisionObject3D

func attach(actor: Node3D, height: float) -> void:
	marker = Label3D.new()
	marker.text = "КЛИН"
	marker.modulate = Color("#ffb05a")
	marker.outline_modulate = Color("#171311")
	marker.font_size = 34
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.position.y = height
	marker.pixel_size = .007
	marker.visibility_range_end = 42.
	marker.visible = false
	actor.add_child(marker)

func feed(strength: float, family: int) -> bool:
	if attempt(strength, TURRET[family]):
		return true
	if marker:
		marker.show()
	if terminal:
		terminal.set_deferred(&"collision_layer", AsterArt.SERVICE_POINT)
	return false

func service(amount: float) -> bool:
	if severity == 0 or amount <= 0.:
		return false
	work += amount
	if work >= SERVICE:
		work = 0.
		severity = 0
		if marker:
			marker.hide()
		if terminal:
			terminal.set_deferred(&"collision_layer", 0)
	return true

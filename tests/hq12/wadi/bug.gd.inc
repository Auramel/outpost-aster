
# Per generation. Advance the serial only on actual translations.
static var _h12_step := 0
var _h12_serial := 0
var _h12_last: Array = []
var _h12_ring: Array = []
var _h12_head := 0
var _h12_sand := false

func _h12_phase(phase: String, start: Vector3, author: AsterBug, operation: String) -> void:
	if kind != Kind.GROUND:
		return
	var end := global_position
	if start != end:
		_h12_serial += 1
		_h12_last = [_h12_serial, _h12_step, Engine.get_physics_frames(), operation,
			author.get_instance_id(), author.generation, Kind.keys()[author.kind], start, end]
	if _h12_step < 9550 or _h12_step > 9822:
		return
	if absf(end.z - 129.01) > 9. or absf(end.x + 34.45) > 9.:
		return
	get_tree().call("_h12_record", self, phase, operation, author)

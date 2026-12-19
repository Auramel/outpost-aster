## Состояние одной установки. Вызывать fired ровно один раз после допуска выстрела.
extends RefCounted

const T4 := [
	preload("masks/t4_0.tres"), preload("masks/t4_1.tres"),
	preload("masks/t4_2.tres"), preload("masks/t4_3.tres"),
	preload("masks/t4_4.tres"), preload("masks/t4_5.tres"),
	preload("masks/t4_6.tres"), preload("masks/t4_7.tres"),
	preload("masks/t4_8.tres"), preload("masks/t4_9.tres"),
	preload("masks/t4_10.tres"), preload("masks/t4_11.tres")
]
const T5 := [preload("masks/t5_left.tres"), preload("masks/t5_right.tres")]
const HEAT_RANGE := 30.0
const GAS_RANGE_SQ := 19.0 * 19.0

var rocket: bool
var last_bore := -1
var variant := 0
var heat := PackedFloat64Array()
var idle := PackedFloat64Array()
var _skins: Array[RefCounted] = []
var _active := PackedInt32Array([0, 1])
var _pending := false
var _permitted := true
var _gain := 1.0

func _init(is_rocket: bool) -> void:
	rocket = is_rocket
	heat.resize(12 if rocket else 2)
	idle.resize(heat.size())
	idle.fill(60.0)

## Тот самый MeshInstance3D, на котором запекали маски. Оба слоя наследуют откат.
func mount(heat_script: Script, parent: MeshInstance3D) -> void:
	assert(_skins.is_empty() and parent != null)
	heat_script.prepare()
	for i in 2:
		var skin: RefCounted = heat_script.new()
		skin.mount(parent, T4[_active[i]] if rocket else T5[i])
		skin.piece.name = "Fx03Tint%d" % i
		skin.piece.visibility_range_end = HEAT_RANGE
		_skins.append(skin)
		_apply(i)

## Т4 чередует кассеты (+X, −X). У Т5 первой стреляет левая труба (−X).
func fired(shots_before: int) -> int:
	last_bore = posmod(shots_before, heat.size())
	variant = (variant + 1 + shots_before % 3) & 3
	idle[last_bore] = 0.0
	heat[last_bore] = minf(1.0, heat[last_bore] + (.58 if rocket else .85))
	_pending = true
	# При интервале от 0.27 с на одной стороне горяч только последний порт.
	var side := last_bore & 1
	_active[side] = last_bore
	if rocket and not _skins.is_empty():
		_skins[side].piece.mesh = T4[last_bore]
	_apply(side)
	return last_bore

func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	_pending = false
	if last_bore == -1:
		return
	var hold := .095 if rocket else 1.05
	for i in heat.size():
		if heat[i] <= 0.0:
			continue
		var previous := idle[i]
		idle[i] += delta
		var cooling := maxf(0.0, idle[i] - maxf(previous, hold))
		heat[i] = maxf(0.0, heat[i] - cooling / (1.05 if rocket else 16.0))
		if _active[i & 1] == i:
			_apply(i & 1)

## Использовать существующий общий Burst.GasBudget. Часы бюджета ведёт только AsterEffects.
func request_gas(budget: RefCounted, distance_sq: float, visible: bool) -> bool:
	if not _pending:
		return false
	_pending = false
	return _permitted and distance_sq <= GAS_RANGE_SQ and budget.request(true, distance_sq, visible)

func set_view(permitted: bool, moonlight: float) -> void:
	var gain := lerpf(.90, 1.0, clampf(moonlight, 0.0, 1.0))
	if _permitted == permitted and is_equal_approx(gain, _gain):
		return
	_gain = gain
	_permitted = permitted
	for side in _skins.size():
		_apply(side)

func _apply(side: int) -> void:
	if not _skins.is_empty():
		var value := heat[_active[side]]
		# The narrow rim falls behind the gas on a dark map. Use the full
		# FX‑01 palette above its cold cutoff without changing thermal state.
		if rocket and value > .22:
			value = lerpf(.22, .96, sqrt(clampf(inverse_lerp(.22, .58, value), 0.0, 1.0)))
		_skins[side].update(value * _gain, _permitted)

func reset() -> void:
	last_bore = -1
	variant = 0
	_pending = false
	idle.fill(60.0)
	heat.fill(0.0)
	for side in _skins.size():
		_apply(side)

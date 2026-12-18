## Draw only an offline-trimmed skin. Never duplicate the complete gun.
## No screen copy, distortion pass, shadow, light or ticking scene.
extends RefCounted

const STEPS := 32
static var _palette: Array[StandardMaterial3D] = []
var piece: MeshInstance3D
var _grade := -1

static func prepare() -> void:
	if not _palette.is_empty():
		return
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.vertex_color_use_as_albedo = true
		m.albedo_color = Color(.81, .112 + t * .078, .049, .46 * t * t)
		_palette.append(m)

## Parent is exactly the source MeshInstance3D used by the baker.
func mount(parent: MeshInstance3D, skin: Mesh) -> void:
	assert(piece == null and skin != null and not _palette.is_empty())
	piece = MeshInstance3D.new()
	piece.name = "BarrelTint"
	piece.mesh = skin
	piece.layers = parent.layers
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	piece.hide()
	parent.add_child(piece)

func update(temperature: float, permitted := true) -> void:
	var grade := roundi(smoothstep(.22, 1.0, temperature) * STEPS) if permitted else 0
	if _grade == grade:
		return
	_grade = grade
	piece.visible = grade > 0
	if grade > 0:
		piece.material_override = _palette[grade]

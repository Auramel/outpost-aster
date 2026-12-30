extends RefCounted

const STEEL := Color("#282b2d")
const EDGE := Color("#51565a")
const SLOT := Color("#111518")
const PAINT := Color("#e8dfb5")

var finishes := {}

func _finish(mesh: MeshInstance3D, color: Color) -> void:
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if color==PAINT:
		return
	if not finishes.has(color):
		var steel := ShaderMaterial.new()
		steel.shader = preload("res://scripts/sight_steel.gdshader")
		steel.set_shader_parameter("finish",color)
		finishes[color] = steel
	mesh.material_override = finishes[color]

# Millimetres in the sight frame, with the tip of the post at the origin.
func _mount(art: Node3D, socket: String, height: float) -> Node3D:
	var mesh := art.get_node(socket) as MeshInstance3D
	mesh.hide()
	var mount := Node3D.new()
	mount.name = socket+"Mount"
	mount.position = Vector3(mesh.position.x,height,0)
	mount.basis = Basis(Vector3.UP,PI*.5).scaled(Vector3.ONE*.001)
	art.add_child(mount)
	return mount

func _bar(parent: Node3D, center: Vector3, size: Vector3, color := STEEL, angle := 0.) -> void:
	var bar := AsterArt.box(parent,size,center,color,color==PAINT)
	bar.rotation.z = angle
	_finish(bar,color)

func _pin(parent: Node3D, center: Vector3, radius: float) -> void:
	var pin := AsterArt.primitive(parent,"cylinder",Vector3(radius*2.,1.4,radius*2.),center,EDGE)
	pin.rotation.x = PI*.5
	_finish(pin,EDGE)
	_bar(parent,center+Vector3.BACK*.74,Vector3(radius*1.6,.65,.1),SLOT,.48)

func setup(art: Node3D) -> void:
	var aim := art.get_node("Aim") as Node3D
	aim.position.y += .025
	var front := _mount(art,"FrontSight",aim.position.y)
	_bar(front,Vector3(0,-53,0),Vector3(13,25,11))
	_bar(front,Vector3(0,-35,0),Vector3(32,12,10))
	_bar(front,Vector3(0,-24,0),Vector3(8,10,7),SLOT)
	_bar(front,Vector3(0,-10,0),Vector3(3.2,20,3.2),SLOT)
	_bar(front,Vector3(0,-2.7,1.65),Vector3(2.6,4.6,.15),PAINT)
	var rear := _mount(art,"RearSight",aim.position.y)
	_bar(rear,Vector3(0,-55,0),Vector3(32,10,15))
	_bar(rear,Vector3(0,-47,0),Vector3(24,7,9),SLOT)
	_bar(rear,Vector3(0,-10,0),Vector3(42,5,7))
	_bar(rear,Vector3(0,-13,0),Vector3(33,2,6),SLOT)
	for side: float in [-1.,1.]:
		_bar(front,Vector3(side*15,-17,0),Vector3(3,28,8))
		_bar(front,Vector3(side*18,3,0),Vector3(3,15,8),STEEL,-.46*side)
		_bar(rear,Vector3(side*10,-29,0),Vector3(5,35,6))
		_bar(rear,Vector3(side*16,-4,0),Vector3(10,8,7))
		_bar(rear,Vector3(side*10,-4.8,0),Vector3(4.5,8.4,6.8),STEEL,-.48*side)
		_bar(rear,Vector3(side*19.6,-5.7,0),Vector3(3.2,9,6.7),STEEL,side*.25)
		_bar(rear,Vector3(side*16,-.28,3.53),Vector3(9,.56,.14),EDGE)
		_bar(rear,Vector3(side*14,-2,3.6),Vector3(4,1,.25),PAINT)
		_pin(rear,Vector3(side*17,-8,3.6),1.9)
		_pin(rear,Vector3(side*10,-55,7.5),2.5)
		for i in 7:
			var width := 3.6 if i%2==0 else 1.8
			_bar(rear,Vector3(side*(7.5+width*.5),-17-i*4,3.1),Vector3(width,.58,.25),PAINT)
	for i in 3:
		_bar(rear,Vector3(0,-21-i*8,0),Vector3(16,1.2,2),SLOT)

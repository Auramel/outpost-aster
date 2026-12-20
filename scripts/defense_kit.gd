extends RefCounted
## Dress the existing slope, leaves or fixed bearing. No physics bodies or
## per-frame geometry. All instances sharing a rank and damage state share a mesh.
const Hardware := preload("res://scripts/hardware_mesh.gd")
const Fort = preload("res://scripts/fortification_tuning.gd")
const RAIL := Color("#6a6457")
const LIGHT := Color("#dbbd87")
const JOINT := Color("#3d3833")
const OCHRE := Color("#e5a645")
const PLATE := Color("#c59b67")
const ASH := Color("#251d19")
const STEEL := Color("#87867a")

static var _cache := {}
var _panels: Array[MeshInstance3D] = []
var _profile: AsterFortificationTuning
var _kind: Fort.Kind
var _stage := 0
var _id := -1

func _attach(parent: Node3D, at: Vector3, basis: Basis, size: Vector3) -> void:
	var part := MeshInstance3D.new()
	part.name = "LaminatedShield"
	part.visible = false
	part.transform = Transform3D(basis.scaled_local(size), at)
	part.visibility_range_end = 145.
	part.visibility_range_end_margin = 8.
	parent.add_child(part)
	_panels.append(part)

func install_wall(wall: AsterStructure, profile: AsterFortificationTuning, kind: Fort.Kind) -> void:
	_kind = kind
	if wall.is_gate:
		for i in 2:
			var width := wall._gate_leaf_width
			var offset := width * (-.5 if i == 0 else .5)
			for side: float in [1., -1.]:
				_attach(wall._gate_leaves[i], Vector3(offset,wall.ceiling*.5,side*wall._gate_leaf_depth*.5),
					Basis(Vector3.UP, PI if side < 0 else 0.), Vector3(width*.88,wall.ceiling*.89,.48))
	elif wall.is_core:
		for sign_x: float in [-1.,1.]:
			_attach(wall._body_visual, Vector3(sign_x*1.14, 1.94, -.05), Basis.IDENTITY, Vector3(1.86,3.54,.8))
	else:
		# The authored canyon revetments rake backwards. Work in a tangent frame
		# so the full height of the stiffener stays flush with each bank.
		var front := wall.outward.normalized()
		var right := Vector3.UP.cross(front)
		var slope := 1.06 if wall.is_outwork else .75
		var up := (Vector3.UP - front * slope).normalized()
		var basis := Basis(right, up, right.cross(up))
		var tall := wall.ceiling
		var center := Vector3.UP * tall*.465 - front * (1.22 if wall.is_outwork else tall * .465 * slope - .60)
		var width := 1.63 if wall.is_outwork else 1.74
		for i: float in [-1.,0.,1.]:
			var station := center + right * i * (width + .12)
			if wall.is_outwork:
				# Keep the middle row clear of the observation slit and grille.
				for edge: float in [-1.,1.]:
					_attach(wall._body_visual,station + up * edge * tall*.265 / up.y,basis,
						Vector3(width,tall*.21 / up.y,.76))
			else:
				_attach(wall._body_visual,station,basis, Vector3(width,tall*.77 / up.y,1.))
	_bind(profile)

func install_turret(t: AsterTurret, profile: AsterFortificationTuning) -> void:
	_kind = Fort.Kind.TURRET
	var radius: float = [.85,1.08,1.075,.77][t.tuning.type]
	var height: float = [.47,.48,.46,.32][t.tuning.type]
	_attach(t._complete, Vector3.ZERO, Basis.IDENTITY, Vector3(radius, height, radius))
	_bind(profile)

func _bind(profile: AsterFortificationTuning) -> void:
	_profile = profile
	profile.upgraded.connect(_rank_changed)
	_redress()

func _rank_changed(path: int, _level: int) -> void:
	if path >> 1 == _kind:
		_redress()

func condition(fraction: float) -> void:
	var stage := 3 if fraction <= .27 else 2 if fraction <= .55 else 1 if fraction <= .83 else 0
	if _stage == stage:
		return
	_stage = stage
	_redress()

func _redress() -> void:
	if not _profile:
		return
	var frame := _profile.upgrade_level(Fort.branch(_kind, Fort.Path.HP))
	var skin := _profile.upgrade_level(Fort.branch(_kind, Fort.Path.ARMOR))
	var turret := _kind == Fort.Kind.TURRET
	var id := int(turret)*1000 + frame*100 + skin*10 + _stage
	if _id == id:
		return
	_id = id
	for i in _panels.size():
		var panel := _panels[i]
		var damage := _stage
		if _panels.size() > 1 and i != 0:
			damage = maxi(0, _stage - (i % 2 + 1))
		panel.visible = frame + skin + damage > 0
		if not panel.visible:
			panel.mesh = null
			continue
		var key := id - _stage + damage
		if not _cache.has(key):
			var mesh := Hardware.new()
			if turret:
				_bearing(mesh,frame,skin,damage)
			else:
				_cassette(mesh,frame,skin,damage)
			_cache[key] = mesh.finish()
		panel.mesh = _cache[key]

static func _cassette(m: Hardware, frame: int, skin: int, damage: int) -> void:
	for side: float in [-1.,1.]:
		if frame > 0:
			m.plate(Vector3(.421*side,0.,.018), Vector3(.097,.99,.14), RAIL)
			m.plate(Vector3(.421*side,0.,.094), Vector3(.04,.93,.018), LIGHT)
		if frame >= 2:
			for end: float in [-1.,1.]:
				m.plate(Vector3(.375*side,.413*end,.062),Vector3(.211,.132,.105),STEEL)
				m.plate(Vector3(.421*side,.414*end,.12),Vector3(.041,.032,.02),JOINT)
		if frame >= 3:
			m.plate(Vector3(.181*side,-.036,.039),Vector3(.072,.845,.084),RAIL,.025, side * .43)
		if frame >= 4:
			m.plate(Vector3(.394*side,.066,.132), Vector3(.076,.65,.062), PLATE)
			for j in 4:
				m.plate(Vector3(.395*side,j*.053-.18,.166), Vector3(.058,.024,.016), JOINT, .01, .22)
	if frame == 5:
		for y: float in [-.46,0.,.46]:
			m.plate(Vector3(0., y,.149), Vector3(.972,.079,.081),LIGHT,.029)
			m.plate(Vector3(0., y,.192), Vector3(.78,.036,.012),JOINT,.01)
	for i in skin:
		var row: int = [2,0,4,1,3][i]
		var y := (row-2) * .178
		if damage >= 2 and row == 2:
			m.plate(Vector3(.08,y,.091),Vector3(.59,.128,.018),ASH,.03,-.08)
			continue
		var bent := damage >= 3 and row == 1
		var z := .185 if bent else .117
		var a := -.16 if bent else 0.
		m.plate(Vector3(0.,y,z-.039), Vector3(.727,.17,.082), JOINT, .042,a)
		m.plate(Vector3(0.,y,z), Vector3(.689,.151,.067), PLATE if row%2 else LIGHT,.043,a)
		m.plate(Vector3(0.,y+.035,z+.035),Vector3(.40,.017,.007), RAIL,.005,a)
		for s: float in [-1.,1.]:
			m.plate(Vector3(s*.278,y+a*s*.278,z+.036),Vector3(.034,.024,.015),JOINT,.009)
		if i == 0:
			for j in 3:
				m.plate(Vector3(-.12+j*.077,y-.019,z+.04), Vector3(.045,.044,.014), OCHRE,.004,-.29)
	if damage:
		for j in damage:
			var p := Vector3(.06 - j*.105, -.04 + j*.094, .193 if skin > 0 or frame > 3 else .022)
			for k in 6:
				var a := j * .75 + k * TAU / 6.
				var dir := Vector3(-sin(a),cos(a),0.)
				m.plate(p + dir*.116, Vector3(.019,.151,.015), ASH,.008,a)
				m.plate(p + dir*.20 + Vector3(.007,.0, .002), Vector3(.009,.077,.013), JOINT,.004,a-.42)
			m.plate(p, Vector3(.225,.106,.017),ASH,.05,.22+j)
			for k in 5:
				m.plate(p + Vector3(.05*(k-2),-.031,.013), Vector3(.012,.068+k*.009,.011), JOINT,.005,-.7+j*.28)
			m.plate(p+Vector3(.01,-.07,.009),Vector3(.128,.012,.014),Color("bb5925"),.004,-.44)

static func _bearing(m: Hardware, frame: int, skin: int, damage: int) -> void:
	# Two offset rails sit below the working head. Clamps and overlapping
	# segments progress in opposing pairs around the fixed slew bearing.
	if frame > 0:
		m.band(Vector3.ZERO,Vector2(.94,.06),Vector2(.99,.16),JOINT)
		m.band(Vector3.ZERO,Vector2(.99,.16),Vector2(.95,.24),LIGHT)
	if frame > 2:
		m.band(Vector3.ZERO,Vector2(.88,.58),Vector2(.9,.71),RAIL)
		m.band(Vector3.ZERO,Vector2(.9,.71),Vector2(.79,.76),OCHRE,24,true)
	for j in 10:
		var angle := j*TAU/10.
		var rot := Basis(Vector3.UP,angle)
		m.pose = Transform3D(rot,rot * Vector3(0.,0.,.9))
		if frame >= 2:
			m.plate(Vector3(0.,.335,.032),Vector3(.112,.64,.19),STEEL,.045)
		if frame >= 4:
			m.plate(Vector3(0.,.51,.10),Vector3(.19,.27,.12),LIGHT)
		if frame >= 5:
			m.plate(Vector3(0.,.23,.089),Vector3(.27,.29,.15),RAIL)
			m.plate(Vector3(0.,.23,.17),Vector3(.153,.09,.04),OCHRE)
		var segment: int = [0,2,4,3,1][j%5]
		var damaged := damage > 0 and (j in [0,4,7] or (damage > 1 and j in [2,6,9]))
		if segment < skin and not (damaged and damage >= 2):
			m.plate(Vector3(.0,.44,.121),Vector3(.57,.76,.145),JOINT,.09)
			m.plate(Vector3(.0,.46,.184),Vector3(.535,.66,.089),PLATE if j%2 else LIGHT,.08)
			m.plate(Vector3(.0,.59,.23),Vector3(.34,.08,.019),RAIL,.012)
			for s: float in [-1.,1.]:
				m.plate(Vector3(.18*s,.25,.23),Vector3(.052,.085,.023),JOINT)
		if damaged:
			var z := .246 if skin > segment and damage < 2 else .15
			m.plate(Vector3(0.,.44,z),Vector3(.445,.515,.034),ASH,.13,.14)
			for i in damage + 1:
				m.plate(Vector3((i-1)*.063,.39,z+.026),Vector3(.034,.32,.045),RAIL,.012,.28)
			if damage >= 2:
				m.plate(Vector3(.22,.348,.206),Vector3(.144,.495,.094),Color("#884729"),.045,-.38)
				m.plate(Vector3(-.14,.36,.19),Vector3(.07,.58,.047),Color("#ff6922"),.01,.23)

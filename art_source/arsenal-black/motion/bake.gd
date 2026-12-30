extends SceneTree
var wd := OS.get_environment("W")+"/stcs/"
var rig: Skeleton3D
var rest := {}
var seat: Dictionary
var kind: String
var clip: Animation
var time := 0.
var tracks := {}
var idle: Array
var key: String
var objects: Array
var tag: String
var seconds := 0.
var magazine := Transform3D.IDENTITY
var bolt := 0.
var raised := 0.
var lid := 0.
var index := 0
var length := 0
var load_round := false
var playback := 0.
var gun: Transform3D
const DIGITS := ["Index","Middle","Ring","Little","Thumb"]
const ITEMS := {
	"rifle":["mag30","bolt"],"lmg":["ammobox","zatvor"],"sniper":["magazin","bolt"],
	"shotgun":["magazine","slide"],"launcher":["grenade","lock"]
}
func tf(a: Array) -> Transform3D:
	var q: Array = a[0]
	var p: Array = a[1]
	return Transform3D(Basis(Quaternion(-q[0],-q[1],q[2],q[3]).normalized()),Vector3(p[0],p[1],-p[2]))

func put(path: String, data):
	if not tracks.has(path):
		var id := clip.add_track(Animation.TYPE_ROTATION_3D if data is Basis else Animation.TYPE_POSITION_3D)
		tracks[path] = id
		clip.track_set_path(id,NodePath(path))
		clip.track_set_interpolation_loop_wrap(id,false)
	if data is Basis:
		clip.rotation_track_insert_key(tracks[path],time,data.orthonormalized().get_rotation_quaternion())
	else:
		clip.position_track_insert_key(tracks[path],time,data)

func _initialize():
	var model = preload("res://assets/art/models/canyon23/operator/operator.glb").instantiate()
	rig = model.find_children("*","Skeleton3D",true,false)[0]
	for i in rig.get_bone_count():
		rest[String(rig.get_bone_name(i))] = rig.get_bone_global_rest(i).orthonormalized()
	var file := FileAccess.open(wd+"rest.bin",FileAccess.READ)
	for id in ["rifle","lmg","launcher","sniper","shotgun"]:
		kind = id
		seat = file.get_var()
		var library := AnimationLibrary.new()
		var src = JSON.parse_string(FileAccess.get_file_as_string(wd+kind+".json"))
		idle = src.idle.hand[0].map(tf)
		for state in src:
			tag = state
			var data = src[tag]
			clip = Animation.new()
			clip.resource_name = data.name
			clip.set_meta("item",data.item)
			tracks.clear()
			playback = data.fps
			length = data.hand.size()
			clip.step = 1./playback
			clip.length = length/playback
			objects = []
			for j in data.obj.size():
				var m := tf(data.base[j]).affine_inverse()
				var frame := {}
				for n in data.obj[j]:
					frame[n] = m*tf(data.obj[j][n])
				objects.append(frame)
			load_round = tag.begins_with("reload")
			for i in length:
				index = i
				time = i/playback
				bake(data.hand[i].map(tf))
			if tag=="reload_empty":
				print(kind," ",tracks)
			library.add_animation(tag,clip)
		print(kind," ",library.get_animation_list().size()," ",ResourceSaver.save(library,"res://assets/motion/"+kind+".res",ResourceSaver.FLAG_COMPRESS))
	model.free()
	quit()

func part(name: String) -> Transform3D:
	var now: Transform3D = objects[mini(index,objects.size()-1)][name]
	var last: Transform3D = objects[-1][name]
	return Transform3D(now.basis*last.basis.transposed(),now.origin-last.origin)

func bake(h: Array):
	gun = h[21]
	var delta: Transform3D = gun * idle[21].affine_inverse()
	var pivot: Vector3 = seat.HandR.origin
	var move: Vector3 = delta*idle[26].origin - idle[26].origin
	var shift: Vector3 = move/.515 + pivot - delta.basis*pivot
	put("Receiver",shift)
	put("ReceiverTurn",delta.basis)
	for side in [0,1]:
		var k = 5+21*side
		var pole: Vector3 = gun.basis.transposed()*(h[k-2].origin-h[k].origin)
		put("ElbowL" if side==0 else "ElbowR",pole)
	if not load_round and tag not in ["shots","idle_sprint","show"]:
		return
	magazine = Transform3D.IDENTITY
	bolt = 0.
	raised = 0.
	lid = 0.
	if load_round or tag=="shots":
		if load_round:
			magazine = part(ITEMS[kind][0])
			magazine.origin *= 1.77
			if kind=="lmg":
				lid = part("cover").basis.get_rotation_quaternion().get_angle()
				if lid>PI: lid=TAU-lid
		if kind!="launcher":
			var travel := part(ITEMS[kind][1])
			bolt = clampf(travel.origin.length()/.122,0.,1.)
			if kind=="sniper":
				raised = part("bolt_handle").basis.get_rotation_quaternion().get_angle()
				if raised>PI: raised=TAU-raised
				raised *= .7
		put("Magazine",magazine.origin)
		put("MagazineTurn",magazine.basis)
		put("Action",Vector3(bolt,raised,lid))
		if kind=="lmg":
			var f: Dictionary = objects[mini(index,objects.size()-1)]
			var end: Dictionary = objects[-1]
			var feed: Vector3 = f.ammobox.affine_inverse()*f.bullet_1.origin - end.ammobox.affine_inverse()*end.bullet_1.origin
			put("Belt",feed)
	if not load_round and not (kind=="sniper" and tag=="shots") and not (kind=="launcher" and tag=="idle_sprint") and not (kind=="shotgun" and tag=="show"):
		return
	var current = h.map(func(x): return gun.affine_inverse()*x)
	for side in [0,1]:
		hand(current,side)

func window(a: float,b: float,c: float,d: float) -> float:
	return smoothstep(a,b,index)*(1.-smoothstep(c,d,index))

func hand(h: Array,side: int):
	var suffix := "L" if not side else "R"
	var k := 5+21*side
	var start: Vector3 = idle[21].affine_inverse()*idle[k].origin
	var wr: Vector3 = h[k].origin
	var hand_rest: Transform3D = seat["Hand"+suffix]
	var gap := wr.distance_to(start)
	var blend := smoothstep(.005,.072,gap)
	var target: Vector3 = hand_rest.origin + (wr-start)*1.78
	var axis: Vector3 = (h[k+4].origin+h[k+7].origin)*.5-wr
	var across: Vector3 = h[k+10].origin-h[k+1].origin
	var inward := Vector3(.7468 if not side else -.7468,0,.665)
	var palm := Basis.looking_at(axis,across.cross(axis)*(-1. if side else 1.))*Basis.looking_at(Vector3.DOWN,inward).transposed()
	var offset := Vector3.ZERO
	var hold := 0.
	var charging := 0.
	var fasten := 0.
	if kind=="rifle":
		if side:
			offset = Vector3(.093,-.206,.073)
			hold = window(12,19,25,32)+window(50,62,72,80)
			if tag=="reload": hold = maxf(hold,window(23,28,33,42))
			if tag=="reload_empty": charging = window(80,87,94,100)
		else:
			blend = 0.
	if kind=="shotgun":
		if not side and load_round:
			offset = Vector3(-.092,-.198,.071)
			hold = window(7,13,20,26)+window(43,54,74,82)
		if side and tag=="reload_empty": charging=window(96,105,121,129)
	if kind=="sniper":
		if not side and load_round:
			var extra := 24 if tag=="reload_empty" else 0
			offset=Vector3(-.097,-.12,.071)
			hold=window(6+extra,15+extra,36+extra,44+extra)+window(49+extra,57+extra,76+extra,85+extra)
		if side:
			if tag=="shots": charging=window(8,13,38,44)
			if tag=="reload_empty": charging=window(1,9,21,30)+window(118,129,142,155)
	if kind=="lmg":
		if side:
			offset=Vector3(.171,-.172,.093)
			hold=window(90,105,136,146) if tag=="reload" else window(61,74,93,103)+window(123,135,159,166)
			if tag=="reload_empty": charging=window(249,259,275,288)
		else:
			blend *= smoothstep(.032,.086,gap)
	if kind=="launcher":
		if side: blend=0.
		if not side and load_round:
			target = hand_rest.origin + (wr-start)*1.27
			fasten = window(29,35,94,104)
	if hold>0.:
		var mag: Vector3 = seat.mag + magazine.origin
		target = target.lerp(mag+magazine.basis*offset,hold)
		blend = maxf(blend,hold)
	if charging>0.:
		var bolt_offset := Vector3(.091,-.04,.148)
		target = target.lerp(seat.bolt+Vector3.BACK*bolt*.105+bolt_offset,charging)
		blend = maxf(blend,charging)
	if load_round and kind=="lmg" and not side:
		target += Vector3(-.113,.104,-.185)*window(2,9,22,32)
	if tag!="idle_sprint":
		blend *= smoothstep(0.,3.,index)*smoothstep(0.,4.,length-index-1)
	if kind=="launcher" and not side and load_round:
		blend = maxf(blend,fasten)
	put("Hand"+suffix,target)
	put("Palm"+suffix,palm)
	put("Weight"+suffix,Vector3(blend,hold,fasten))
	for d in 5:
		var nodes := ["","Pip","Tip"] if d<4 else ["","Tip"]
		var j := k+1+3*d
		var parent := Basis.IDENTITY
		for n in nodes.size():
			var joint: String = nodes[n]+DIGITS[d]+suffix
			var base: Transform3D = rest[joint]
			var vec: Vector3
			if n==2:
				vec = h[j+n].basis*Vector3.LEFT
			else:
				vec = h[j+n+1].origin-h[j+n].origin
			var dir: Vector3
			if n+1<nodes.size():
				dir = rest[nodes[n+1]+DIGITS[d]+suffix].origin-base.origin
			else:
				dir = base.origin-rest[nodes[n-1]+DIGITS[d]+suffix].origin
			var twist := Basis(Quaternion(dir.normalized(),parent.transposed()*palm.transposed()*vec.normalized()))
			var bind := rig.get_bone_rest(rig.find_bone(joint)).basis
			put(joint,bind*base.basis.transposed()*twist*base.basis)
			parent *= twist

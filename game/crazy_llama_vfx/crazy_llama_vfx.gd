class_name CrazyLlamaVFX
extends Node3D
## Original mobile-friendly stylized VFX. One pooled MultiMesh per primitive.
## World-space visuals only. Keep damage, collision, status and score in gameplay code.

const COPY_OVERLAY = preload("res://crazy_llama_vfx/poop_overlay.gd")
const EFFECTS: Array[String] = [
	"tnt_explosion","rocket_trail","hammer_hit","punch_hit","kick_hit","poop_splash",
	"sticky_slime","stun","electric_shock","fire","ice","healing","respawn",
	"pickup","dust_knockback","victory","grab_lift","throw_arc"
]
const LABELS: Array[String] = [
	"TNT explosion","Rocket smoke trail","Hammer impact","Punch impact","Kick impact","Poop splatter",
	"Sticky slime","Stun stars","Electric shock","Fire hazard","Ice burst","Healing aura","Respawn",
	"Item pickup","Knockback dust","Victory confetti","Grab / lift","Thrown item trail"
]
const GOLD := Color("#ffce43")
const WHITE := Color("#fff9dc")
const ORANGE := Color("#ff9437")
const RED := Color("#ff5635")
const CYAN := Color("#69e9ff")
const BLUE := Color("#2487fa")
const LIME := Color("#a5f344")
const GREEN := Color("#36c85c")
const BROWN := Color("#733a16")
const TAN := Color("#b87938")
const DUST := Color("#c5ab8e")
const PURPLE := Color("#a994ff")
const SMOKE := Color("#4c5261")
const CONFETTI: Array[Color] = [Color("#ff477e"), Color("#ffb62e"), Color("#87ed57"), Color("#32c7ff"), Color("#b289ff"), Color("#fff1b8")]

@export_range(0, 2) var quality: int = 1 # 0 low, 1 medium, 2 high
@export var max_particles: int = 380
@export var automatic_update: bool = true
var rng := RandomNumberGenerator.new()
var meshes: Dictionary = {}
var batches: Dictionary = {}
var active: Array[Dictionary] = []
var statuses: Array[Dictionary] = []
var overlay: Control
var dropped_particles: int = 0
var initialized: bool = false

func _ready() -> void:
	setup()
	rng.randomize()
	set_process(automatic_update)

func setup() -> void:
	if initialized:
		return
	initialized = true
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 10
	ball.rings = 5
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var torus := TorusMesh.new()
	torus.inner_radius = 0.76
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 6
	meshes = {
		"orb":ball, "cube":box, "ring":torus, "spark":_diamond(),
		"star":_outline(5, 1.0, 0.42, true), "splat":_outline(11, 1.0, 0.56, false),
		"cross":_cross_mesh(), "arc":_arc_mesh(), "bolt":_bolt_mesh(),
		"shard":_crystal(), "confetti":_confetti_mesh()
	}
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	for key in meshes:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[key]
		mm.instance_count = 512
		mm.visible_instance_count = 0
		var n := MultiMeshInstance3D.new()
		n.name = "Batch_" + str(key)
		n.multimesh = mm
		n.material_override = mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		batches[key] = mm

func set_quality_level(value: int) -> void:
	quality = clampi(value, 0, 2)
	max_particles = [180, 380, 520][quality]

func _count(n: int) -> int:
	return maxi(1, roundi(n * [0.58, 1.0, 1.30][quality]))

func _mesh(v: PackedVector3Array, idx: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

func _diamond() -> ArrayMesh:
	var v := PackedVector3Array([Vector3(0,0.75,0),Vector3(0,-0.48,0),Vector3(0.23,0,0),Vector3(0,0,0.23),Vector3(-0.23,0,0),Vector3(0,0,-0.23)])
	return _mesh(v, PackedInt32Array([0,2,3,0,3,4,0,4,5,0,5,2,1,3,2,1,4,3,1,5,4,1,2,5]))

func _outline(points: int, radius: float, inside: float, upright: bool) -> ArrayMesh:
	var v := PackedVector3Array([Vector3.ZERO])
	var idx := PackedInt32Array()
	for i in points * 2:
		var angle := TAU * float(i) / float(points * 2)
		var r := radius if i % 2 == 0 else inside
		if not upright:
			r *= 0.84 + 0.16 * sin(i * 2.1)
		v.append(Vector3(cos(angle)*r, sin(angle)*r, 0) if upright else Vector3(cos(angle)*r, 0, sin(angle)*r))
	for i in points * 2:
		idx.append_array([0, i+1, (i+1)%(points*2)+1])
	return _mesh(v, idx)

func _cross_mesh() -> ArrayMesh:
	var coords := PackedVector2Array([Vector2(-0.2,-0.55),Vector2(0.2,-0.55),Vector2(0.2,-0.2),Vector2(0.55,-0.2),Vector2(0.55,0.2),Vector2(0.2,0.2),Vector2(0.2,0.55),Vector2(-0.2,0.55),Vector2(-0.2,0.2),Vector2(-0.55,0.2),Vector2(-0.55,-0.2),Vector2(-0.2,-0.2)])
	var v := PackedVector3Array([Vector3.ZERO])
	var idx := PackedInt32Array()
	for p in coords: v.append(Vector3(p.x,p.y,0))
	for i in coords.size(): idx.append_array([0,i+1,(i+1)%coords.size()+1])
	return _mesh(v,idx)

func _arc_mesh() -> ArrayMesh:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in 19:
		var u := float(i)/18.0
		var theta := lerpf(-1.7,1.7,u)
		var width := 0.38 * pow(sin(PI*u),0.65)
		v.append(Vector3(cos(theta),0,sin(theta)))
		v.append(Vector3(cos(theta)*(1-width),0,sin(theta)*(1-width)))
		if i > 0:
			var j := 2*i
			idx.append_array([j-2,j-1,j,j,j-1,j+1])
	return _mesh(v,idx)

func _bolt_mesh() -> ArrayMesh:
	var xy := PackedVector2Array([Vector2(-0.18,0.78),Vector2(0.12,0.78),Vector2(-0.02,0.19),Vector2(0.30,0.19),Vector2(-0.27,-0.78),Vector2(-0.12,-0.04),Vector2(-0.39,-0.04)])
	var v := PackedVector3Array()
	for p in xy: v.append(Vector3(p.x,p.y,0))
	return _mesh(v,PackedInt32Array([0,1,2,0,2,6,6,2,5,2,3,5,3,4,5]))

func _crystal() -> ArrayMesh:
	var v := PackedVector3Array([Vector3(0,0.83,0),Vector3(0,-0.55,0)])
	for i in 5:
		var theta := TAU*i/5.0
		v.append(Vector3(cos(theta)*0.28,-0.13,sin(theta)*0.28))
	var idx := PackedInt32Array()
	for i in 5:
		idx.append_array([0,i+2,(i+1)%5+2,1,(i+1)%5+2,i+2])
	return _mesh(v,idx)

func _confetti_mesh() -> ArrayMesh:
	return _mesh(PackedVector3Array([Vector3(-0.5,-0.28,0),Vector3(0.5,-0.28,0),Vector3(0.5,0.28,0),Vector3(-0.5,0.28,0)]),PackedInt32Array([0,1,2,0,2,3]))

func _rand_flat() -> Vector3:
	var angle := rng.randf_range(0, TAU)
	return Vector3(cos(angle),0,sin(angle))

func _uniform(n: float) -> Vector3:
	return Vector3(n,n,n)

func _emit(kind: String, pt: Vector3, velocity: Vector3, life: float, size: Vector3, color: Color,
	end_scale: float = 0.2, gravity: float = 0.0, euler: Vector3 = Vector3.ZERO,
	spin: Vector3 = Vector3.ZERO, align: bool = false, delay: float = 0.0,
	critical: bool = false) -> bool:
	if active.size() >= max_particles:
		if not critical:
			dropped_particles += 1
			return false
		var found := -1
		for i in active.size():
			if not active[i].critical:
				found=i
				break
		if found < 0:
			dropped_particles += 1
			return false
		active.remove_at(found)
	active.append({"kind":kind,"origin":pt,"vel":velocity,"life":maxf(life,0.05),"age":-delay,
		"size":size,"color":color,"end":end_scale,"gravity":gravity,"rot":euler,
		"spin":spin,"align":align,"critical":critical})
	return true

func _ring(p: Vector3, col: Color, radius: float, life: float, growth: float = 1.9, elevation: float = 0.04) -> void:
	_emit("ring",p+Vector3.UP*elevation,Vector3.ZERO,life,Vector3(radius,0.045,radius),col,growth,0,Vector3.ZERO,Vector3.ZERO,false,0,true)

func _flash(p: Vector3,col: Color,size: float,life: float) -> void:
	_emit("orb",p,Vector3.ZERO,life,_uniform(size),col,0.12,0,Vector3.ZERO,Vector3.ZERO,false,0,true)

func _sparks(p: Vector3,col: Color,n: int,speed: float,size: float,life: float) -> void:
	for i in _count(n):
		var v := _rand_flat()*rng.randf_range(speed*0.55,speed)
		v.y = rng.randf_range(0.3,1.25)
		_emit("spark",p,v,life*rng.randf_range(0.7,1.15),Vector3(size,size*2.7,size),col,0.25,-3.5,Vector3.ZERO,Vector3.ZERO,true)

func _puffs(p: Vector3,col: Color,n: int,speed: float,size: float,life: float) -> void:
	for i in _count(n):
		var offset := _rand_flat()*rng.randf_range(0.02,0.22)
		var v := _rand_flat()*rng.randf_range(speed*0.35,speed)
		v.y = rng.randf_range(0.14,0.62)
		_emit("orb",p+offset,v,life*rng.randf_range(0.7,1.22),_uniform(size*rng.randf_range(0.65,1.25)),Color(col.r,col.g,col.b,0.8),1.8,0.15,Vector3.ZERO,Vector3.ZERO,false,rng.randf_range(0,0.12))

func _orbit_stars(p: Vector3) -> void:
	for i in 3:
		var theta := TAU * i / 3.0
		var center := p+Vector3.UP*1.78
		if _emit("star",center,Vector3.ZERO,0.66,_uniform(0.15),GOLD,0.76,0,Vector3(0,theta,0),Vector3(0,4.2,1.2),false,0,true):
			active.back()["orbit"] = {"center":center,"angle":theta,"radius":0.44,"speed":4.4}

func play(effect: String, origin: Vector3, direction: Vector3 = Vector3.FORWARD, strength: float = 1.0, seed_value: int = 0) -> bool:
	setup()
	if not EFFECTS.has(effect):
		return false
	if seed_value != 0:
		rng.seed = seed_value
	var d := direction.normalized()
	if d.length_squared() < 0.001:
		d = Vector3.FORWARD
	var p := origin
	var k := clampf(strength,0.4,1.7)
	var first := active.size()
	match effect:
		"tnt_explosion":
			_ring(p,ORANGE,0.32,0.53,4.5)
			_ring(p,Color(1,0.92,0.4,0.85),0.18,0.27,5.1,0.09)
			_flash(p+Vector3.UP*0.45,WHITE,0.92,0.23)
			for i in _count(9):
				var v := _rand_flat()*rng.randf_range(0.4,1.1)
				v.y = rng.randf_range(0.5,1.8)
				_emit("orb",p+Vector3.UP*0.27,v,0.7,_uniform(rng.randf_range(0.35,0.58)),ORANGE if i%2 else RED,1.45,0.18)
			_puffs(p+Vector3.UP*0.25,SMOKE,8,1.4,0.45,1.0)
			_sparks(p+Vector3.UP*0.45,GOLD,13,3.2,0.11,0.66)
			for i in _count(6):
				_emit("cube",p+Vector3.UP*0.15,_rand_flat()*2.0+Vector3.UP*rng.randf_range(1.0,2.5),0.8,_uniform(0.11),DUST,0.6,-7,Vector3.ZERO,Vector3(3,4,2))
		"rocket_trail":
			for i in _count(6):
				var off := -d * float(i)*0.16
				_emit("orb",p+off,-d*0.6+Vector3.UP*0.32,0.68,_uniform(0.13+0.047*i),Color(SMOKE.r,SMOKE.g,SMOKE.b,0.82),2.1,0.1)
			_emit("spark",p,-d*2.8,0.19,Vector3(0.16,0.48,0.16),ORANGE,0.2,0,Vector3.ZERO,Vector3.ZERO,true,0,true)
			_flash(p,WHITE,0.23,0.16)
		"hammer_hit":
			_ring(p,GOLD,0.28,0.38,3.5)
			_emit("arc",p+Vector3.UP*0.43,Vector3.ZERO,0.29,_uniform(0.98),ORANGE,1.1,0,Vector3(0.5,atan2(d.x,d.z),0),Vector3(0,2,0),false,0,true)
			_emit("star",p+Vector3.UP*0.75,Vector3.UP*0.23,0.34,_uniform(0.46),WHITE,0.7,0,Vector3(0,0,0.4),Vector3(0,0,2),false,0,true)
			_sparks(p+Vector3.UP*0.28,GOLD,10,2.3,0.12,0.5)
			_puffs(p+Vector3.UP*0.04,DUST,7,1.45,0.24,0.6)
		"punch_hit":
			var hit := p+Vector3.UP*1.05
			_emit("star",hit,Vector3.ZERO,0.28,_uniform(0.42),WHITE,0.4,0,Vector3(0,0,0.35),Vector3(0,0,2.7),false,0,true)
			_flash(hit,CYAN,0.48,0.23)
			_sparks(hit,Color("#6ad8fa"),7,1.7,0.09,0.37)
			_ring(p,CYAN,0.18,0.24,2.0)
		"kick_hit":
			_emit("arc",p+Vector3.UP*0.47,Vector3.ZERO,0.4,_uniform(1.1),PURPLE,1.25,0,Vector3(0.3,atan2(d.x,d.z),0),Vector3(0,3.2,0),false,0,true)
			_emit("arc",p+Vector3.UP*0.51,Vector3.ZERO,0.28,_uniform(0.87),WHITE,1.1,0,Vector3(0.3,atan2(d.x,d.z)+0.2,0),Vector3(0,3.2,0),false,0,true)
			_sparks(p+Vector3.UP*0.45,CYAN,9,2.1,0.1,0.46)
			_puffs(p,DUST,5,1.3,0.22,0.52)
		"poop_splash":
			var hit := p+Vector3.UP*1.32
			_emit("splat",hit,Vector3(0,-0.12,0),0.94,Vector3(0.5,0.52,0.5),BROWN,0.94,0,Vector3(PI/2,0,0.1),Vector3.ZERO,false,0,true)
			_emit("splat",p+Vector3.UP*0.035,Vector3.ZERO,1.5,_uniform(0.55),BROWN,1.22,0,Vector3.ZERO,Vector3(0,0.3,0),false,0,true)
			for i in _count(13):
				var v := _rand_flat()*rng.randf_range(0.7,1.7)+Vector3.UP*rng.randf_range(0.1,1.4)
				_emit("orb",hit,v,0.58,_uniform(rng.randf_range(0.08,0.19)),TAN if i%4==0 else BROWN,0.5,-5.2)
			_puffs(hit+Vector3.UP*0.2,Color("#a2b548"),4,0.15,0.17,0.75)
		"sticky_slime":
			_emit("splat",p+Vector3.UP*0.04,Vector3.ZERO,1.9,_uniform(0.74),GREEN,1.12,0,Vector3.ZERO,Vector3.ZERO,false,0,true)
			_emit("splat",p+Vector3.UP*0.05,Vector3.ZERO,1.55,_uniform(0.49),LIME,1.17,0,Vector3(0,0.35,0))
			_ring(p,LIME,0.32,0.65,2.2)
			for i in _count(10):
				var pt := p+_rand_flat()*rng.randf_range(0.1,0.72)+Vector3.UP*0.14
				_emit("orb",pt,Vector3.UP*rng.randf_range(0.3,0.8),0.72,_uniform(rng.randf_range(0.08,0.16)),LIME,0.46,0)
		"stun":
			_orbit_stars(p)
			_ring(p,GOLD,0.26,0.42,1.5,1.54)
			_sparks(p+Vector3.UP*1.8,WHITE,4,0.5,0.055,0.45)
		"electric_shock":
			for i in _count(7):
				var theta := TAU*float(i)/7.0
				var off := Vector3(cos(theta)*0.45,rng.randf_range(0.48,1.35),sin(theta)*0.45)
				_emit("bolt",p+off,Vector3.UP*0.25,0.40,Vector3(0.65,0.73,0.65),CYAN if i%2 else WHITE,0.72,0,Vector3(0,theta,0.2*(-1 if i%2 else 1)),Vector3(0,2,1),false,0,true)
			_ring(p,BLUE,0.28,0.46,3.1)
			_sparks(p+Vector3.UP*0.85,CYAN,8,1.35,0.08,0.35)
		"fire":
			_ring(p,ORANGE,0.48,0.70,1.4)
			for i in _count(11):
				var off := _rand_flat()*rng.randf_range(0.0,0.54)
				_emit("spark",p+off+Vector3.UP*0.28,Vector3.UP*rng.randf_range(0.54,1.45),0.68,Vector3(0.38,0.72,0.38),RED if i%3==0 else ORANGE,0.04,0.4,Vector3.ZERO,Vector3.ZERO,true,rng.randf_range(0,0.12))
				_emit("orb",p+off+Vector3.UP*0.13,Vector3.UP*0.8,0.47,_uniform(0.23),GOLD,0.16,0.3)
			_sparks(p+Vector3.UP*0.45,GOLD,5,0.6,0.06,0.7)
		"ice":
			_ring(p,CYAN,0.38,0.54,2.6)
			for i in _count(10):
				var h := _rand_flat()
				_emit("shard",p+h*rng.randf_range(0.15,0.62)+Vector3.UP*0.30,h*0.32+Vector3.UP*0.5,0.82,Vector3(0.38,0.68,0.38),CYAN if i%2 else Color("#d6ffff"),0.78,-0.28,Vector3(h.z*0.2,0,h.x*0.25),Vector3(0,0.3,0))
			_sparks(p+Vector3.UP*0.6,WHITE,8,1.6,0.065,0.52)
		"healing":
			_ring(p,GREEN,0.42,0.85,1.9)
			_ring(p,LIME,0.32,0.62,1.7,0.37)
			for i in _count(7):
				var off := _rand_flat()*rng.randf_range(0.24,0.65)+Vector3.UP*rng.randf_range(0.3,1.1)
				_emit("cross",p+off,Vector3.UP*rng.randf_range(0.45,0.95),0.85,_uniform(0.24),LIME if i%2 else WHITE,0.65,0,Vector3(0,rng.randf_range(-0.6,0.6),0),Vector3(0,0.8,0),false,0,true)
			_sparks(p+Vector3.UP*0.4,GREEN,6,0.6,0.06,0.6)
		"respawn":
			_ring(p,CYAN,0.35,0.86,2.8)
			_ring(p,WHITE,0.27,0.68,2.0,0.95)
			_ring(p,BLUE,0.45,0.76,1.4,1.58)
			for i in _count(7):
				var off := _rand_flat()*rng.randf_range(0.28,0.58)
				_emit("spark",p+off+Vector3.UP*0.34,Vector3.UP*rng.randf_range(1.5,2.6),0.72,Vector3(0.12,0.95,0.12),CYAN,0.45,0,Vector3.ZERO,Vector3.ZERO,true)
			_flash(p+Vector3.UP*0.9,Color(0.35,0.8,1.0,0.55),1.0,0.37)
		"pickup":
			_ring(p,GOLD,0.16,0.45,3.0)
			_emit("star",p+Vector3.UP*0.55,Vector3.UP*0.75,0.54,_uniform(0.36),GOLD,0.36,0,Vector3(0,0,0.25),Vector3(0,2.0,2.2),false,0,true)
			_sparks(p+Vector3.UP*0.45,WHITE,7,1.2,0.08,0.45)
		"dust_knockback":
			_ring(p,Color(0.9,0.77,0.58,0.6),0.32,0.4,3.3)
			for i in _count(11):
				var v := d*rng.randf_range(0.6,2.25)+_rand_flat()*0.46+Vector3.UP*rng.randf_range(0.2,0.85)
				_emit("orb",p+Vector3.UP*0.10,v,0.68,_uniform(rng.randf_range(0.16,0.34)),Color(DUST.r,DUST.g,DUST.b,0.8),2.0,-0.48)
		"victory":
			for i in _count(30):
				var off := _rand_flat()*rng.randf_range(0.15,0.72)+Vector3.UP*rng.randf_range(0.7,1.5)
				_emit("confetti",p+off,_rand_flat()*rng.randf_range(0.75,1.9)+Vector3.UP*rng.randf_range(1.5,2.6),1.55,_uniform(rng.randf_range(0.10,0.17)),CONFETTI[i%CONFETTI.size()],0.85,-3.3,Vector3(rng.randf(),rng.randf(),rng.randf()),Vector3(4.8,4.1,5.5),false,rng.randf_range(0,0.15))
			for i in 3:
				_emit("star",p+Vector3.UP*1.25+_rand_flat()*0.45,Vector3.UP*1.1,0.9,_uniform(0.22),GOLD,0.45,-0.7,Vector3.ZERO,Vector3(0,2,1))
		"grab_lift":
			_ring(p,GOLD,0.32,0.48,1.8,0.10)
			_ring(p,WHITE,0.28,0.45,1.6,1.18)
			for i in _count(6):
				var off := _rand_flat()*rng.randf_range(0.28,0.57)
				_emit("spark",p+off+Vector3.UP*0.48,Vector3.UP*1.6,0.46,Vector3(0.12,0.5,0.12),GOLD,0.4,0,Vector3.ZERO,Vector3.ZERO,true)
		"throw_arc":
			for i in _count(7):
				var off := -d*float(i)*0.12+Vector3.UP*(0.25+0.055*i)
				_emit("spark",p+off,d*0.75,0.42,Vector3(0.10,0.35,0.1),WHITE if i%2 else GOLD,0.16,0,Vector3.ZERO,Vector3.ZERO,true)
			_ring(p,GOLD,0.18,0.28,2.5)
	# Strength changes visual size, not game damage or range.
	for i in range(first,active.size()):
		var part: Dictionary = active[i]
		part.size *= k
		part.vel *= k
	return true

func start_status(target: Node3D, effect: String, seconds: float, interval: float = 0.45, offset: Vector3 = Vector3.ZERO) -> void:
	if not is_instance_valid(target) or not EFFECTS.has(effect):
		return
	for status in statuses:
		if status.target.get_ref() == target and status.effect == effect:
			status.left = maxf(status.left,seconds)
			status.interval = maxf(0.08,interval)
			status.offset = offset
			return
	if statuses.size() < 64:
		statuses.append({"target":weakref(target),"effect":effect,"left":maxf(0.0,seconds),"interval":maxf(0.08,interval),"timer":0.0,"offset":offset})

func stop_status(target: Node3D, effect: String) -> void:
	for i in range(statuses.size()-1,-1,-1):
		if statuses[i].target.get_ref() == target and statuses[i].effect == effect:
			statuses.remove_at(i)

func show_poop_screen(seconds: float = 1.8, seed_value: int = 0) -> void:
	# Only call for local victim after server confirms hit.
	if not is_instance_valid(overlay):
		var layer := CanvasLayer.new()
		layer.name = "Local_Poop_Overlay"
		layer.layer = 20
		add_child(layer)
		overlay = COPY_OVERLAY.new()
		layer.add_child(overlay)
	overlay.splatter(seconds,seed_value)

func clear_all() -> void:
	active.clear()
	statuses.clear()
	for key in batches:
		batches[key].visible_instance_count = 0

func _process(delta: float) -> void:
	advance(delta)

func _instance(p: Dictionary) -> Dictionary:
	var t: float = maxf(0.0,p.age)
	var u: float = clampf(t/p.life,0,1)
	var pos: Vector3 = p.origin+p.vel*t + Vector3.UP*(0.5*p.gravity*t*t)
	if p.has("orbit"):
		var orbit: Dictionary = p.orbit
		var theta: float = orbit.angle + orbit.speed*t
		pos = orbit.center + Vector3(cos(theta)*orbit.radius,0.06*sin(theta*2),sin(theta)*orbit.radius)
	var size: Vector3 = p.size * lerpf(1.0,p.end,smoothstep(0,1,u))
	var rot: Vector3 = p.rot+p.spin*t
	var basis := Basis.from_euler(rot)
	if p.align:
		var direction: Vector3 = p.vel+Vector3.UP*p.gravity*t
		if direction.length_squared() > 0.001:
			basis = Basis(Quaternion(Vector3.UP,direction.normalized())) * basis
	basis = basis * Basis.from_scale(size)
	var color: Color = p.color
	color.a *= (1.0-smoothstep(0.50,1.0,u))
	return {"kind":p.kind,"transform":Transform3D(basis,pos),"color":color}

func advance(delta: float) -> void:
	setup()
	for i in range(statuses.size()-1,-1,-1):
		var s: Dictionary = statuses[i]
		s.left -= delta
		var target: Node3D = s.target.get_ref()
		if not is_instance_valid(target) or s.left <= 0:
			statuses.remove_at(i)
			continue
		s.timer -= delta
		if s.timer <= 0:
			play(s.effect,target.global_position+s.offset)
			s.timer = s.interval
	for i in range(active.size()-1,-1,-1):
		active[i].age += delta
		if active[i].age >= active[i].life:
			active.remove_at(i)
	var counts: Dictionary = {}
	for key in batches: counts[key] = 0
	for part in active:
		if part.age < 0: continue
		var key: String = part.kind
		var index: int = counts[key]
		var mm: MultiMesh = batches[key]
		if index >= mm.instance_count: continue
		var data := _instance(part)
		mm.set_instance_transform(index,data.transform)
		mm.set_instance_color(index,data.color)
		counts[key] = index+1
	for key in batches:
		batches[key].visible_instance_count = counts[key]

func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in active:
		if p.age >= 0 and p.age < p.life:
			out.append(_instance(p))
	return out

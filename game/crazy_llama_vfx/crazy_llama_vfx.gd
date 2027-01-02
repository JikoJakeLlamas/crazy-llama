class_name CrazyLlamaVFX
extends Node3D
## Original mobile-friendly stylized VFX. One pooled MultiMesh per primitive.
## World-space visuals only. Keep damage, collision, status and score in gameplay code.

const EFFECTS: Array[String] = [
	"tnt_explosion","rocket_trail","hammer_hit","punch_hit","kick_hit","poop_splash",
	"sticky_slime","stun","electric_shock","lava_splash","ice","healing","respawn",
	"pickup","dust_knockback","victory","grab_lift","throw_arc",
	"stink_cloud","tornado","poof","sand_wade","sand_sink","sand_gulp",
	"singed","water_splash","swim","swim_out","freeze_over","ice_burst"
]
const SPRAY: Array[Color] = [Color(0.86,0.97,1.0), Color(0.62,0.88,0.98), Color(0.97,1.0,1.0)]
const FOAM: Array[Color] = [Color(0.97,1.0,1.0,0.95), Color(0.86,0.96,1.0,0.75), Color(0.74,0.90,0.98,0.0)]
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
## What a cloud looks like from its birth to its end.
const FIRE: Array[Color] = [Color(1.0, 0.95, 0.36), Color(1.0, 0.82, 0.26), Color(1.0, 0.50, 0.10), Color(0.86, 0.26, 0.06, 0.85), Color(0.34, 0.22, 0.22, 0.6)]
const PLUME: Array[Color] = [Color(0.42, 0.22, 0.14, 0.55), Color(0.30, 0.27, 0.33, 0.9), Color(0.47, 0.45, 0.53, 0.85), Color(0.68, 0.66, 0.73, 0.7)]
const EXHAUST: Array[Color] = [Color(1.0, 0.90, 0.35), Color(1.0, 0.50, 0.14), Color(0.55, 0.50, 0.55), Color(0.80, 0.80, 0.86)]
const DIRT: Array[Color] = [Color(0.95, 0.84, 0.68, 0.85), Color(0.84, 0.73, 0.61, 0.7)]
const STINK: Array[Color] = [Color(0.80, 0.92, 0.30), Color(0.55, 0.76, 0.20), Color(0.48, 0.60, 0.26)]
const AIR: Array[Color] = [Color(0.97, 1.0, 1.0, 0.85), Color(0.76, 0.88, 1.0, 0.7)]
const DUNE: Array[Color] = [Color(0.66, 0.51, 0.33, 0.85), Color(0.48, 0.36, 0.22, 0.75)]
const CONFETTI: Array[Color] = [Color("#ff477e"), Color("#ffb62e"), Color("#87ed57"), Color("#32c7ff"), Color("#b289ff"), Color("#fff1b8")]

@export_range(0, 2) var quality: int = 1 # 0 low, 1 medium, 2 high
@export var max_particles: int = 380
@export var automatic_update: bool = true
var rng := RandomNumberGenerator.new()
var meshes: Dictionary = {}
var batches: Dictionary = {}
var active: Array[Dictionary] = []
var statuses: Array[Dictionary] = []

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
	var round_ := SphereMesh.new()
	round_.radius = 0.5
	round_.height = 1.0
	round_.radial_segments = 18
	round_.rings = 9
	var flat := PlaneMesh.new()
	flat.size = Vector2(2, 2)
	meshes.merge({"puff": round_, "glow": QuadMesh.new(), "wave": flat, "burn": flat})
	var own := {}
	for k in ["puff", "glow", "wave", "burn"]:
		own[k] = ShaderMaterial.new()
		own[k].shader = load("res://crazy_llama_vfx/%s.gdshader" % ("wave" if k == "burn" else k))
		if k != "glow": own[k].set_shader_parameter("cells", load("res://arenas/lava_cells.png"))
	own["burn"].set_shader_parameter("burnt", true)
	# Rings lie below the smoke, light shines over it.
	own["burn"].render_priority = -2
	own["wave"].render_priority = -1
	own["glow"].render_priority = 1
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
		n.material_override = own.get(key, mat)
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
		var v := _rand_flat()*rng.randf_range(speed*0.5,speed*1.4)
		v.y = rng.randf_range(0.14,0.62)
		_cloud(p+_rand_flat()*rng.randf_range(0.02,0.22),v,life*rng.randf_range(0.8,1.3),size*rng.randf_range(0.7,1.3),[Color(col, 0.9)],1.8,2.0,0.15,rng.randf_range(0,0.12))

## A lump of smoke or fire that runs through some colours. `drag` stops it, as air does.
func _cloud(pt: Vector3, velocity: Vector3, life: float, size: float, colours: Array[Color], end_scale := 1.8, drag := 2.5, gravity := 0.0, delay := 0.0) -> bool:
	var turn := Vector3(rng.randf(),rng.randf(),rng.randf())*TAU
	var spin := Vector3(rng.randf_range(-1.2,1.2),rng.randf_range(-1.2,1.2),rng.randf_range(-1.2,1.2))
	if not _emit("puff",pt,velocity,life,_uniform(size),colours[0],end_scale,gravity,turn,spin,false,delay): return false
	active.back()["colours"] = colours
	active.back()["drag"] = drag
	return true

## A soft ring on the ground.
func _wave(p: Vector3, col: Color, radius: float, life: float, growth: float, delay := 0.0) -> void:
	_emit("wave",p+Vector3.UP*0.11,Vector3.ZERO,life,Vector3(radius,1,radius),col,growth,0,Vector3(0,rng.randf()*TAU,0),Vector3.ZERO,false,delay,true)

func _glow(p: Vector3, col: Color, size: float, life: float, growth := 0.5) -> void:
	_emit("glow",p,Vector3.ZERO,life,_uniform(size),col,growth,0,Vector3.ZERO,Vector3.ZERO,false,0,true)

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
			_emit("burn",p+Vector3.UP*0.09,Vector3.ZERO,4.0,Vector3(1.3,1,1.3),Color(0.10,0.06,0.05,1.0),1.08,0,Vector3(0,rng.randf()*TAU,0),Vector3.ZERO,false,0.04,true)
			_wave(p,Color(1,0.90,0.62,0.95),0.42,0.42,4.9)
			_wave(p,Color(0.93,0.78,0.58,0.7),0.5,0.75,3.5,0.06)
			_glow(p+Vector3.UP*0.6,Color(1.0,0.93,0.65),5.6,0.20,0.7)
			_glow(p+Vector3.UP*0.7,Color(1.0,0.50,0.12,0.75),6.4,0.62,0.55)
			for i in _count(10):
				var out := Vector3.FORWARD.rotated(Vector3.UP,TAU*(i+rng.randf()*0.6)/_count(10))
				_cloud(p+Vector3.UP*0.12+out*0.3,out*rng.randf_range(4.0,5.6)+Vector3.UP*0.3,rng.randf_range(0.7,1.05),rng.randf_range(0.4,0.65),DIRT,2.1,3.8,0.2)
			for i in _count(9):
				var v := _rand_flat()*rng.randf_range(0.2,1.3)
				v.y = rng.randf_range(1.4,3.4)
				_cloud(p+Vector3.UP*rng.randf_range(0.3,0.8)+_rand_flat()*0.35,v,rng.randf_range(1.3,2.1),rng.randf_range(0.7,1.05),PLUME,2.0,1.5,0.25,rng.randf_range(0.16,0.42))
			for i in _count(14):
				var v := _rand_flat()*rng.randf_range(1.0,7.0)
				v.y = rng.randf_range(0.6,7.5)
				_cloud(p+Vector3.UP*0.3+_rand_flat()*0.2,v,rng.randf_range(0.55,1.0),1.35-v.length()*0.08,FIRE,1.5,4.2,0.6,rng.randf_range(0.0,0.06))
			_sparks(p+Vector3.UP*0.45,GOLD,14,4.2,0.10,0.75)
			for i in _count(9):
				var v := _rand_flat()*rng.randf_range(0.8,2.8)+Vector3.UP*rng.randf_range(2.6,5.2)
				_emit("glow",p+Vector3.UP*0.4,v,rng.randf_range(0.8,1.35),_uniform(rng.randf_range(0.28,0.5)),Color(1.0,0.62,0.18),0.35,-6.0)
			for i in _count(7):
				_emit("cube",p+Vector3.UP*0.15,_rand_flat()*rng.randf_range(1.4,2.8)+Vector3.UP*rng.randf_range(2.0,4.2),0.95,_uniform(rng.randf_range(0.08,0.15)),Color(0.30,0.22,0.19),0.7,-9,Vector3(i,i*2,0),Vector3(6,8,5))
		"stink_cloud":
			_wave(p,Color(0.72,0.90,0.25,0.7),0.4,0.6,4.0)
			for i in _count(14):
				var v := _rand_flat()*rng.randf_range(0.5,3.2)
				v.y = rng.randf_range(0.1,1.3)
				_cloud(p+Vector3.UP*0.35+_rand_flat()*0.25,v,rng.randf_range(1.5,2.5),rng.randf_range(0.5,0.85),STINK,1.8,2.3,0.12,rng.randf_range(0,0.2))
			for i in _count(7):
				_emit("orb",p+_rand_flat()*rng.randf_range(0.2,0.9)+Vector3.UP*0.3,Vector3.UP*rng.randf_range(0.5,1.1),1.3,_uniform(rng.randf_range(0.06,0.13)),Color(0.86,1.0,0.35,0.9),1.5,0,Vector3.ZERO,Vector3.ZERO,false,rng.randf_range(0.1,0.7))
		"tornado":
			for i in 3: _wave(p,Color(0.85,0.94,1.0,0.75),0.45,0.7,3.6,i*0.16)
			for i in _count(20):
				var up := float(i)/_count(20)
				if _cloud(p+Vector3.UP*(0.15+up*2.4),Vector3.UP*0.5,1.35,0.30+up*0.42,AIR,1.35,0.0,0.0,up*0.18):
					active.back()["orbit"] = {"center":active.back().origin,"angle":i*2.4,"radius":0.16+up*0.85,"speed":9.0-up*3.0}
			_sparks(p+Vector3.UP*0.3,WHITE,10,2.6,0.08,0.7)
			_puffs(p,DUST,8,3.0,0.34,0.8)
		"poof":
			for i in _count(8):
				var v := _rand_flat()*rng.randf_range(0.8,2.6)
				v.y = rng.randf_range(-0.4,1.9)
				_cloud(p+v*0.05,v,rng.randf_range(0.45,0.75),rng.randf_range(0.25,0.45),AIR,1.5,3.2,0.3)
		"sand_wade":
			_wave(p,Color(0.74,0.62,0.45,0.30),0.34,1.1,2.3)
			for i in _count(4):
				_emit("orb",p+_rand_flat()*0.3+Vector3.UP*0.05,_rand_flat()*0.7+Vector3.UP*rng.randf_range(0.8,1.5),0.5,_uniform(rng.randf_range(0.05,0.10)),DUNE[i%2],0.6,-6.0)
			_cloud(p+_rand_flat()*0.25+Vector3.UP*0.06,_rand_flat()*0.5+Vector3.UP*0.25,0.7,0.26,DUNE,1.7)
		"sand_sink":
			_wave(p,Color(0.70,0.58,0.42,0.38),0.38,1.1,2.6)
			_wave(p,Color(0.22,0.15,0.08,0.45),0.30,0.9,2.2,0.1)
			for i in _count(4):
				# Bubbles: they swell beside the body and burst.
				_emit("puff",p+_rand_flat()*rng.randf_range(0.42,0.75)+Vector3.UP*0.03,Vector3.UP*0.12,rng.randf_range(0.4,0.7),_uniform(rng.randf_range(0.09,0.17)),Color(0.58,0.44,0.28),1.9,0,Vector3(i,i,0),Vector3.ZERO,false,rng.randf_range(0,0.25))
			for i in _count(7):
				_emit("orb",p+_rand_flat()*0.36+Vector3.UP*0.05,_rand_flat()*rng.randf_range(0.5,1.5)+Vector3.UP*rng.randf_range(1.2,2.6),0.65,_uniform(rng.randf_range(0.05,0.12)),DUNE[i%2],0.6,-7.0)
			for i in _count(3):
				_cloud(p+_rand_flat()*0.45+Vector3.UP*0.08,_rand_flat()*0.7+Vector3.UP*0.35,0.9,rng.randf_range(0.26,0.42),DUNE,1.7)
		"sand_gulp":
			for i in 3: _wave(p,[Color(0.74,0.62,0.45,0.55),Color(0.22,0.15,0.08,0.5),Color(0.70,0.58,0.42,0.4)][i],0.4,1.1,4.6-i*0.7,i*0.16)
			for i in _count(20):
				var v := _rand_flat()*rng.randf_range(0.3,2.0)+Vector3.UP*rng.randf_range(2.6,5.6)
				_emit("orb",p+_rand_flat()*0.22,v,rng.randf_range(0.8,1.15),_uniform(rng.randf_range(0.07,0.19)),DUNE[i%2],0.65,-9.5)
			for i in _count(6):
				_cloud(p+Vector3.UP*0.15+_rand_flat()*0.15,_rand_flat()*0.5+Vector3.UP*rng.randf_range(1.8,4.2),rng.randf_range(0.7,1.1),rng.randf_range(0.34,0.55),DUNE,1.5,2.6,-2.0)
			for i in _count(10):
				var out := Vector3.FORWARD.rotated(Vector3.UP,TAU*(i+rng.randf()*0.5)/_count(10))
				_cloud(p+Vector3.UP*0.1+out*0.25,out*rng.randf_range(2.2,3.4)+Vector3.UP*0.5,rng.randf_range(0.7,1.1),rng.randf_range(0.26,0.42),DUNE,1.9,3.2)
			for i in 3:
				_emit("puff",p+_rand_flat()*0.35+Vector3.UP*0.04,Vector3.UP*0.1,0.5,_uniform(0.16+0.05*i),Color(0.58,0.44,0.28),2.0,0,Vector3(i,i,0),Vector3.ZERO,false,0.75+0.28*i,true)
		"rocket_trail":
			for i in _count(4):
				_cloud(p-d*float(i)*0.17+_rand_flat()*0.05,-d*rng.randf_range(0.4,1.4)+_rand_flat()*0.25+Vector3.UP*0.25,rng.randf_range(0.7,1.1),0.24+0.05*i,EXHAUST,2.3,2.2,0.3)
			_glow(p,Color(1.0,0.66,0.22),1.5,0.16)
			_emit("spark",p,-d*2.8,0.19,Vector3(0.16,0.48,0.16),ORANGE,0.2,0,Vector3.ZERO,Vector3.ZERO,true,0,true)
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
		"lava_splash":
			_wave(p,Color(1.0,0.72,0.22,0.9),0.4,0.6,3.2)
			_glow(p+Vector3.UP*0.5,Color(1.0,0.50,0.12,0.8),3.6,0.4)
			for i in _count(16):
				var v := _rand_flat()*rng.randf_range(0.5,2.6)+Vector3.UP*rng.randf_range(2.8,6.4)
				_emit("puff",p+Vector3.UP*0.1,v,rng.randf_range(0.75,1.15),_uniform(rng.randf_range(0.10,0.24)),Color(1.0,0.62,0.10),0.6,-9.5)
			for i in _count(6):
				_cloud(p+Vector3.UP*0.2+_rand_flat()*0.3,_rand_flat()*0.8+Vector3.UP*rng.randf_range(0.8,2.2),rng.randf_range(0.5,0.8),rng.randf_range(0.4,0.65),FIRE,1.3,2.4)
			for i in _count(6):
				_cloud(p+Vector3.UP*0.5+_rand_flat()*0.3,_rand_flat()*0.5+Vector3.UP*rng.randf_range(1.2,2.4),rng.randf_range(1.1,1.7),rng.randf_range(0.45,0.7),PLUME,1.9,1.4,0.2,rng.randf_range(0.1,0.35))
		"singed":
			_cloud(p+_rand_flat()*0.15,_rand_flat()*0.25+Vector3.UP*rng.randf_range(0.9,1.5),rng.randf_range(0.8,1.2),rng.randf_range(0.24,0.36),PLUME,2.0,1.0)
		"water_splash":
			for i in 3: _wave(p,Color(0.90,0.98,1.0,0.85-i*0.15),0.45,0.9,5.4-i*0.9,i*0.13)
			for i in _count(24):
				# The crown that jumps up around whoever falls in.
				var out := Vector3.FORWARD.rotated(Vector3.UP,TAU*(i+rng.randf()*0.6)/_count(24))
				_emit("orb",p+out*0.35,out*rng.randf_range(0.9,2.3)+Vector3.UP*rng.randf_range(3.0,6.2),rng.randf_range(0.75,1.1),_uniform(rng.randf_range(0.09,0.24)),SPRAY[i%3],0.55,-11.0)
			for i in _count(9):
				_cloud(p+_rand_flat()*0.3+Vector3.UP*0.1,_rand_flat()*1.1+Vector3.UP*rng.randf_range(1.6,3.8),rng.randf_range(0.5,0.9),rng.randf_range(0.36,0.62),FOAM,1.5,2.6,-2.5)
			for i in _count(10):
				var out := Vector3.FORWARD.rotated(Vector3.UP,TAU*(i+rng.randf()*0.5)/_count(10))
				_cloud(p+out*0.4+Vector3.UP*0.08,out*rng.randf_range(1.8,2.9)+Vector3.UP*0.3,rng.randf_range(0.6,0.9),rng.randf_range(0.24,0.40),FOAM,1.6,3.0)
		"swim":
			_wave(p,Color(0.88,0.97,1.0,0.55),0.42,0.9,2.9)
			for i in _count(6):
				_emit("orb",p+_rand_flat()*rng.randf_range(0.2,0.6),_rand_flat()*rng.randf_range(0.5,1.5)+Vector3.UP*rng.randf_range(1.6,3.2),0.6,_uniform(rng.randf_range(0.05,0.13)),SPRAY[i%3],0.6,-10.0)
			for i in _count(3):
				_cloud(p+_rand_flat()*0.45,_rand_flat()*0.7+Vector3.UP*0.5,0.5,rng.randf_range(0.20,0.34),FOAM,1.5)
		"swim_out":
			_wave(p,Color(0.90,0.98,1.0,0.6),0.4,0.7,3.6)
			for i in _count(12):
				_emit("orb",p+_rand_flat()*0.3+Vector3.UP*rng.randf_range(0.2,1.0),_rand_flat()*rng.randf_range(0.4,1.6)+Vector3.UP*rng.randf_range(1.2,3.0),0.75,_uniform(rng.randf_range(0.05,0.14)),SPRAY[i%3],0.55,-10.0)
		"freeze_over":
			_glow(p+Vector3.UP*0.7,Color(0.55,0.90,1.0,0.85),4.2,0.5)
			for i in 2: _wave(p,Color(0.94,1.0,1.0,0.9),0.5,0.8,3.4+i*1.5,i*0.1)
			for i in _count(14):
				# Needles of ice shoot out over the water.
				var way := TAU*(i+rng.randf()*0.4)/_count(14)
				var out := Vector3(sin(way),0,cos(way))
				_emit("shard",p+out*rng.randf_range(0.45,0.8)+Vector3.UP*0.05,out*0.9+Vector3.UP*0.12,rng.randf_range(0.7,1.1),Vector3(0.24,rng.randf_range(0.55,0.95),0.24),SPRAY[i%3],0.85,0,Vector3(cos(way)*0,way,0)+Vector3(1.15,0,0))
			for i in _count(10):
				_cloud(p+_rand_flat()*0.5+Vector3.UP*0.15,_rand_flat()*rng.randf_range(0.9,2.1)+Vector3.UP*0.25,rng.randf_range(0.9,1.5),rng.randf_range(0.40,0.66),FOAM,2.0,2.6)
			_sparks(p+Vector3.UP*0.9,WHITE,14,2.4,0.075,0.8)
		"ice_burst":
			_glow(p+Vector3.UP*0.8,Color(0.75,0.96,1.0,0.8),3.6,0.3)
			for i in 3: _wave(p,Color(0.92,0.99,1.0,0.8),0.45,0.9,5.0-i*0.9,i*0.14)
			for i in _count(22):
				var v := _rand_flat()*rng.randf_range(1.0,4.2)+Vector3.UP*rng.randf_range(2.2,6.0)
				var s := rng.randf_range(0.16,0.42)
				_emit("shard",p+_rand_flat()*0.4+Vector3.UP*rng.randf_range(0.2,1.3),v,rng.randf_range(0.8,1.15),Vector3(s,s*rng.randf_range(1.0,1.8),s),SPRAY[i%3],0.6,-11.0,Vector3(rng.randf(),rng.randf(),rng.randf())*TAU,Vector3(rng.randf_range(-9,9),rng.randf_range(-9,9),rng.randf_range(-9,9)))
			for i in _count(9):
				_cloud(p+_rand_flat()*0.35+Vector3.UP*rng.randf_range(0.2,1.1),_rand_flat()*rng.randf_range(0.8,2.2)+Vector3.UP*0.8,rng.randf_range(0.6,1.0),rng.randf_range(0.40,0.66),FOAM,1.8,2.8)
			_sparks(p+Vector3.UP*0.8,WHITE,16,3.4,0.08,0.9)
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
				_cloud(p+Vector3.UP*0.10,v*1.5,rng.randf_range(0.6,0.95),rng.randf_range(0.20,0.40),DIRT,1.9,2.6)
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

func clear_all() -> void:
	active.clear()
	statuses.clear()
	for key in batches:
		batches[key].visible_instance_count = 0

func _process(delta: float) -> void:
	advance(delta)

func _place(p: Dictionary) -> Transform3D:
	var t: float = maxf(0.0,p.age)
	var u: float = clampf(t/p.life,0,1)
	var gone: float = t
	if p.get("drag",0.0) > 0.0: gone = (1.0-exp(-p.drag*t))/p.drag
	var pos: Vector3 = p.origin+p.vel*gone + Vector3.UP*(0.5*p.gravity*t*t)
	if p.has("orbit"):
		var orbit: Dictionary = p.orbit
		var theta: float = orbit.angle + orbit.speed*t
		pos = orbit.center + p.vel*gone + Vector3(cos(theta)*orbit.radius,0.06*sin(theta*2),sin(theta)*orbit.radius)
	var size: Vector3 = p.size * lerpf(1.0,p.end,smoothstep(0,1,u))
	var rot: Vector3 = p.rot+p.spin*t
	var basis := Basis.from_euler(rot)
	if p.align:
		var direction: Vector3 = p.vel+Vector3.UP*p.gravity*t
		if direction.length_squared() > 0.001:
			basis = Basis(Quaternion(Vector3.UP,direction.normalized())) * basis
	return Transform3D(basis * Basis.from_scale(size),pos)

func _colour(p: Dictionary) -> Color:
	var u: float = clampf(maxf(0.0,p.age)/p.life,0,1)
	var color: Color = p.color
	if p.has("colours"):
		var list: Array[Color] = p.colours
		var at := u*(list.size()-1)
		color = list[int(at)].lerp(list[mini(int(at)+1,list.size()-1)],at-int(at))
	color.a *= (1.0-smoothstep(0.50,1.0,u))
	return color

var _still := false      # nothing to show, and that has been drawn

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
	if active.is_empty() and _still: return
	_still = active.is_empty()
	var counts: Dictionary = {}
	for key in batches: counts[key] = 0
	for part in active:
		if part.age < 0: continue
		var key: String = part.kind
		var index: int = counts[key]
		var mm: MultiMesh = batches[key]
		if index >= mm.instance_count: continue
		mm.set_instance_transform(index,_place(part))
		mm.set_instance_color(index,_colour(part))
		counts[key] = index+1
	for key in batches:
		batches[key].visible_instance_count = counts[key]

func snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in active:
		if p.age >= 0 and p.age < p.life:
			out.append({"kind":p.kind,"transform":_place(p),"color":_colour(p)})
	return out

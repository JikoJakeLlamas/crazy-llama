class_name Avatar
extends RefCounted
## What a player looks like, packed into one whole number so it travels with the name.
## The parts come from the two Crazy Llama avatar studios (see tools/avatars_from_blend.py). Looks never change how anyone fights.
enum { GENDER, SKIN, HAIR, BODY, EYES, NOSE, BROWS, MOUTH }
const SLOTS := ["Character", "Skin", "Hair", "Body", "Eyes", "Nose", "Eyebrows", "Mouth"]
const COUNT := [2, 4, 11, 4, 6, 6, 6, 6]
const SHIFT := [0, 1, 3, 7, 9, 12, 15, 18]
const BITS := [1, 2, 4, 2, 3, 3, 3, 3]
const MAX := (1 << 21) - 1
const SHAPE := {BODY: "Body", EYES: "Eyes", NOSE: "Nose", BROWS: "Brows", MOUTH: "Mouth"}
const SKIN_COLORS := [Color(0.98, 0.76, 0.6), Color(0.93, 0.64, 0.45), Color(0.72, 0.45, 0.27), Color(0.43, 0.24, 0.14)]
const _BODY := ["Normal", "Slim", "Athletic", "Stocky"]
const NAMES := [
	[["Male", "Female"], ["Fair", "Warm", "Tan", "Deep"],
		["Cap", "Hero Sweep", "Spiky Crop", "Pompadour", "Curtain Bangs", "Curly Top", "Quiff", "Side Fringe", "Wolf Cut", "Bowl Fringe", "Fauxhawk"], _BODY,
		["Original", "Round", "Almond", "Determined", "Relaxed", "Upturned"], ["Original", "Button", "Broad", "Petite", "Straight", "Lifted"],
		["Original", "Straight", "Arched", "Fierce", "Soft", "Playful"], ["Neutral", "Thin", "Wide", "Soft Smile", "Smirk", "Full Lips"]],
	[["Male", "Female"], ["Fair", "Warm", "Tan", "Deep"],
		["Bald", "High Ponytail", "Pixie", "Bob", "Pigtails", "Space Buns", "Wavy", "Long Straight", "Double Braids", "Messy Bun", "Curly"], _BODY,
		["Original", "Round", "Almond", "Narrow", "Soft", "Upturned"], ["Original", "Button", "Broad", "Petite", "Defined", "Upturned"],
		["Original", "Straight", "High Arch", "Fierce", "Soft", "Quirky"], ["Neutral", "Thin", "Wide", "Soft Smile", "Smirk", "Full Lips"]]]

static var _parts := {}
static var _materials := {}
static var _meshes := {}

static func pick(code: int, slot: int) -> int:
	return (code >> SHIFT[slot]) & ((1 << BITS[slot]) - 1)

static func with(code: int, slot: int, value: int) -> int:
	var mask: int = ((1 << BITS[slot]) - 1) << SHIFT[slot]
	return (code & ~mask) | (posmod(value, COUNT[slot]) << SHIFT[slot])

## Turns any number, also one invented by a modified client, into a valid look.
static func clean(code: int) -> int:
	var c := 0
	for s in COUNT.size(): c = with(c, s, pick(code, s))
	return c

static func random() -> int:
	var c := 0
	for s in COUNT.size(): c = with(c, s, randi() % COUNT[s])
	# Bald is a choice, not something to be dealt.
	if pick(c, GENDER) == 1 and pick(c, HAIR) == 0: c = with(c, HAIR, randi_range(1, 10))
	return c

static func label(code: int, slot: int) -> String:
	return NAMES[pick(code, GENDER)][slot][pick(code, slot)]

static func title(code: int) -> String:
	return "%s, %s" % [label(code, GENDER), label(code, HAIR)]

# ---------------------------------------------------------------- meshes, clients only

static func part(name_: String, fine: bool) -> AvatarPart:
	var path := "res://avatars/%s%s.res" % [name_, "" if fine else "_light"]
	if not _parts.has(path): _parts[path] = load(path)
	return _parts[path]

static func body_name(code: int) -> String:
	return "f_base" if pick(code, GENDER) == 1 else "m_cap" if pick(code, HAIR) == 0 else "m_base"

static func rest(code: int) -> PackedVector3Array:
	return part(body_name(code), false).rest

## `clean` skin takes no shadows: in a close-up those of single locks look like stains on the face.
## Players are small in a match, so half the picture is enough there; `fine` is for close-ups.
static func material(texture: String, clean := false, fine := true) -> StandardMaterial3D:
	var half: bool = not fine and Settings.data.quality < 2
	var key := texture + ("+" if clean else "") + ("-" if half else "")
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = Pictures.take("res://avatars/%s.webp" % texture, half)
		m.albedo_color = Color(0.88, 0.855, 0.885) if clean else Color(0.86, 0.86, 0.89)     # keeps white shirts and skin from burning out in the sun
		m.texture_repeat = false      # the lowest rows would mix with the top of the picture
		m.roughness = 0.75
		m.metallic_specular = 0.25
		if clean:      # light runs softly round the cheeks and the jaw
			m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
			m.roughness = 0.7      # also how far the light wraps, and how much it pales
			m.metallic_specular = 0.12
		m.disable_receive_shadows = clean
		_materials[key] = m
	return _materials[key]

## Body and hair as one mesh with the chosen shapes worked in. `fine` is the full model for close-ups.
static func mesh(code: int, fine := false) -> ArrayMesh:
	var key := code * 2 + int(fine)
	if _meshes.has(key): return _meshes[key]
	if _meshes.size() > 80: _meshes.clear()
	var g := "f" if pick(code, GENDER) == 1 else "m"
	var m := ArrayMesh.new()
	_surface(m, part(body_name(code), fine), code, material("%s_skin%d" % [g, pick(code, SKIN)], fine, fine))
	var hair := pick(code, HAIR)
	if hair > 0: _surface(m, part("%s_hair%02d" % [g, hair], fine), 0, material("%s_hair%02d" % [g, hair], false, fine))
	_meshes[key] = m
	return m

static func _surface(m: ArrayMesh, p: AvatarPart, code: int, mat: Material) -> void:
	var v := p.vertices.duplicate()
	var normals := p.normals.duplicate()
	for slot in SHAPE:
		var n := pick(code, slot)
		if n == 0: continue
		var k := "%s_%02d" % [SHAPE[slot], n]
		if not p.shape_index.has(k): continue
		var at: PackedInt32Array = p.shape_index[k]
		var by: PackedVector3Array = p.shape_move[k]
		var turn: PackedVector3Array = p.shape_turn[k]
		for i in at.size():
			v[at[i]] += by[i]
			normals[at[i]] += turn[i]
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	for i in normals.size(): normals[i] = normals[i].normalized()
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = p.uvs
	a[Mesh.ARRAY_BONES] = p.bones
	a[Mesh.ARRAY_WEIGHTS] = p.weights
	a[Mesh.ARRAY_INDEX] = p.indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], p.lods)
	m.surface_set_material(m.get_surface_count() - 1, mat)

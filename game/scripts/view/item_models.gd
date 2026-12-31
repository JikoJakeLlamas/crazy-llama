class_name ItemModels
extends RefCounted
## The 25 pickup models of Crazy_Llama_Arenas_and_Objects.blend, converted by tools/make_world.gd.
## The origin is the middle of the object, or the grip of what is held like a club.
static var _cache := {}

static func mesh(t: int) -> ArrayMesh:
	if not _cache.has(t):
		_cache[t] = load("res://items/%02d.res" % t)
		_cache[t].surface_set_material(0, Forge.material())
	return _cache[t]

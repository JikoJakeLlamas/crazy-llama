class_name ArenaNav
extends Resource
## The ways through an arena, worked out once by tools/make_nav.gd because it takes a cheap phone several seconds.
@export var ids: PackedInt32Array           # cells one can stand on, + N * N on a deck
@export var ways: PackedInt32Array          # for each: a bit for every neighbour one can walk to, see Arena.neighbour
@export var safe: PackedVector3Array

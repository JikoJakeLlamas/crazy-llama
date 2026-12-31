class_name AvatarPart
extends Resource
## One piece of a customizable character (a body or a hairdo), made by tools/make_avatars.gd.
## Arrays are ready for a mesh surface. Shapes hold only the vertices they move.
@export var vertices: PackedVector3Array
@export var normals: PackedVector3Array
@export var uvs: PackedVector2Array
@export var bones: PackedInt32Array
@export var weights: PackedFloat32Array
@export var indices: PackedInt32Array
@export var lods := {}                       # screen error -> indices
@export var shape_index := {}                # "Eyes_03" -> vertex numbers
@export var shape_move := {}                 # "Eyes_03" -> how far each of them moves
@export var shape_turn := {}                 # "Eyes_03" -> how their normals change
@export var rest: PackedVector3Array         # bodies only: where the 16 bones of Rig.B stand

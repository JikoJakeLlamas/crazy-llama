class_name ItemDef
extends Resource
## One pickup type. Edit data/items/*.tres to tune.

enum Kind { MELEE, LAUNCHER, BOMB, IMPACT, ROLLER, TRAP, CONSUME, TEAM_HEAL }
enum Rarity { COMMON, RARE, LEGENDARY }
enum Effect { NONE, STUN, FREEZE, SLOW, SLIP, POOP, DIZZY, LAUNCH, HEAL, SPEED, SHIELD, INVINCIBLE }

@export var id := 0
@export var title := ""
@export_multiline var hint := ""
@export var kind := Kind.IMPACT
@export var rarity := Rarity.COMMON
@export var damage := 0
@export var knockback := 5.0
@export var effect := Effect.NONE
@export var effect_time := 0.0
## Blast radius for bombs, trigger radius for traps, body radius for rollers.
@export var radius := 0.5
@export var fuse := 0.0
@export var uses := 1
@export var heavy := false
@export var amount := 0
@export var bounce := 0.3
@export var color := Color.WHITE

## Something to fight with, and not a drink or a shield for yourself.
func is_weapon() -> bool:
	return kind != Kind.CONSUME and kind != Kind.TEAM_HEAL

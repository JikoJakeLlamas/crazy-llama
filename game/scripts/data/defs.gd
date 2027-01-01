class_name Defs
extends RefCounted
## Read-only access to the shared balance and item resources.

const VERSION := 7
const ITEM_COUNT := 25
const ITEM_FILES := ["hammer", "rocket_launcher", "tnt", "bowling_ball", "frying_pan", "rock", "wooden_crate",
	"tire", "barrel", "giant_ball", "freeze_bomb", "stun_bomb", "sticky_slime", "banana_peel", "tornado_bomb",
	"poop", "stink_bomb", "spring_glove", "water_balloon", "fake_box", "healing_potion", "speed_boost", "shield",
	"team_heal_bomb", "invincibility"]
const ARENAS := ["Factory Madness", "Crazy Playground", "Lava Island", "Frozen Kingdom", "Wild Jungle"]
const TEAM_COLORS := [Color(0.95, 0.27, 0.22), Color(0.2, 0.5, 1.0)]
const BOT_NAMES := ["Bonk", "Wobble", "Pickles", "Noodle", "Biscuit", "Zoomer", "Potato", "Waffles", "Gizmo", "Turnip",
	"Bubbles", "Nacho", "Spud", "Tofu", "Muffin", "Doodle", "Pudding", "Squeak", "Rocket", "Mango"]

# Button bits sent by clients. These are requests, the server decides what happens.
const B_PUNCH := 1
const B_KICK := 2
const B_GRAB := 4
const B_THROW := 8
const B_DROP := 16
const B_JUMP := 32
const B_DODGE := 64
const B_RUN := 128       # held down, unlike the others

# How many different looks a punch (attack 1) and a kick (attack 2) have. Only the looks differ, see Rig._punch and Rig._kick.
const MOVES := {1: 8, 2: 8}

static var _bal: Balance
static var _items: Array[ItemDef] = []

static var bal: Balance:
	get:
		if _bal == null:
			_bal = load("res://data/balance.tres")
		return _bal

## type is 1..25, the same number as in the design document.
static func item(type: int) -> ItemDef:
	if _items.is_empty():
		for f in ITEM_FILES:
			_items.append(load("res://data/items/%s.tres" % f))
	return _items[type - 1]

static func team_color(team: int, ffa: bool) -> Color:
	if ffa:
		return Color.from_hsv(fmod(team * 0.381966, 1.0), 0.75, 1.0)
	return TEAM_COLORS[clampi(team, 0, 1)]

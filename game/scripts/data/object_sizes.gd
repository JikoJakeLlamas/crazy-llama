class_name ObjectSizes
extends RefCounted
## LAKI NG MGA OBJECT. Ang mga numero lang ang baguhin, sa metro (ang pinakamahabang gilid ng object).
## Pangsukat: ang isang character ay mga 1.9 metro ang taas.
##   Una    = kapag hawak o ibinabato.
##   Ikalawa = kapag nakalapag at puwedeng pulutin.
## Itsura lang ang nagbabago. Ang damage, abot at laki ng pagsabog ay nasa data/items.
const METRES := {
	1: [1.18, 1.06],     # Hammer
	2: [1.18, 1.06],     # Rocket Launcher
	3: [1.52, 1.36],     # TNT
	4: [1.40, 1.26],     # Bowling Ball
	5: [1.38, 1.24],     # Frying Pan
	6: [1.36, 1.23],     # Rock
	7: [1.32, 1.19],     # Wooden Crate
	8: [1.32, 1.19],     # Tire
	9: [1.26, 1.14],     # Barrel
	10: [1.66, 0.91],    # Giant Ball
	11: [1.24, 1.13],    # Freeze Bomb
	12: [1.24, 1.13],    # Stun Bomb
	13: [1.35, 1.22],    # Sticky Slime
	14: [1.60, 1.44],    # Banana Peel
	15: [1.24, 1.13],    # Tornado Bomb
	16: [1.58, 1.42],    # Poop
	17: [1.24, 1.13],    # Stink Bomb
	18: [1.56, 1.40],    # Spring Boxing Glove
	19: [1.38, 1.24],    # Water Balloon
	20: [1.54, 1.38],    # Fake Item Box
	21: [1.36, 1.22],    # Healing Potion
	22: [1.40, 1.26],    # Speed Boost
	23: [1.54, 1.38],    # Shield
	24: [1.24, 1.13],    # Team Healing Bomb
	25: [1.44, 1.29],    # Invincibility
}

static func held(t: int) -> float: return _factor(t, 0)
static func lying(t: int) -> float: return _factor(t, 1)

static func _factor(t: int, k: int) -> float:
	return clampf(METRES[t][k], 0.1, 5.0) / ItemModels.mesh(t).get_aabb().get_longest_axis_size()

extends SceneTree
## Writes the default balance and item resources. Running it again RESETS any tuning.
const K := ItemDef.Kind
const R := ItemDef.Rarity
const E := ItemDef.Effect

func _init() -> void:
	ResourceSaver.save(Balance.new(), "res://data/balance.tres")
	var t := [
		["Hammer", "Punch button swings it", K.MELEE, R.RARE, 20, 9.0, E.LAUNCH, 0.0, 0.5, 0.0, 6, true, 0, 0.2, Color(0.75, 0.2, 0.2)],
		["Rocket Launcher", "Throw/Use fires. Two shots", K.LAUNCHER, R.LEGENDARY, 25, 9.0, E.LAUNCH, 0.0, 2.4, 0.0, 2, true, 0, 0.0, Color(0.3, 0.55, 0.3)],
		["TNT", "Throw it and run", K.BOMB, R.LEGENDARY, 25, 10.0, E.LAUNCH, 0.0, 3.4, 1.4, 1, false, 0, 0.3, Color(0.9, 0.15, 0.1)],
		["Bowling Ball", "Rolls through people", K.ROLLER, R.COMMON, 15, 6.0, E.NONE, 0.0, 0.45, 0.0, 1, true, 0, 0.05, Color(0.2, 0.2, 0.6)],
		["Frying Pan", "Punch button goes BONG", K.MELEE, R.RARE, 15, 3.0, E.STUN, 0.8, 0.5, 0.0, 6, false, 0, 0.3, Color(0.3, 0.3, 0.34)],
		["Rock", "Simple. Classic", K.IMPACT, R.COMMON, 10, 5.0, E.NONE, 0.0, 0.4, 0.0, 1, false, 0, 0.2, Color(0.55, 0.55, 0.55)],
		["Wooden Crate", "Breaks on heads", K.IMPACT, R.COMMON, 10, 6.0, E.NONE, 0.0, 0.55, 0.0, 1, true, 0, 0.0, Color(0.7, 0.48, 0.25)],
		["Tire", "Bounces and rolls", K.ROLLER, R.COMMON, 10, 6.0, E.NONE, 0.0, 0.5, 0.0, 1, false, 0, 0.7, Color(0.15, 0.15, 0.17)],
		["Barrel", "Rolling knockback", K.ROLLER, R.COMMON, 15, 8.0, E.NONE, 0.0, 0.55, 0.0, 1, true, 0, 0.1, Color(0.85, 0.45, 0.1)],
		["Giant Ball", "Shoves everybody", K.ROLLER, R.RARE, 10, 11.0, E.NONE, 0.0, 0.9, 0.0, 1, true, 0, 0.6, Color(1.0, 0.4, 0.7)],
		["Freeze Bomb", "Brief freeze", K.BOMB, R.RARE, 5, 0.0, E.FREEZE, 1.4, 2.4, 0.0, 1, false, 0, 0.2, Color(0.5, 0.85, 1.0)],
		["Stun Bomb", "Brief stun", K.BOMB, R.RARE, 5, 0.0, E.STUN, 1.1, 2.4, 0.0, 1, false, 0, 0.2, Color(1.0, 0.9, 0.2)],
		["Sticky Slime", "Slows whoever steps in it", K.TRAP, R.COMMON, 0, 0.0, E.SLOW, 2.0, 1.5, 0.0, 1, false, 0, 0.0, Color(0.35, 0.9, 0.25)],
		["Banana Peel", "You know what it does", K.TRAP, R.COMMON, 0, 0.0, E.SLIP, 0.9, 0.6, 0.0, 1, false, 0, 0.0, Color(1.0, 0.88, 0.2)],
		["Tornado Bomb", "Blows everyone away", K.BOMB, R.LEGENDARY, 10, 11.0, E.LAUNCH, 0.0, 3.2, 0.0, 1, false, 0, 0.2, Color(0.75, 0.8, 0.9)],
		["Poop", "Lands on the face. They cannot see!", K.IMPACT, R.COMMON, 0, 1.0, E.POOP, 3.5, 0.45, 0.0, 1, false, 0, 0.0, Color(0.45, 0.28, 0.12)],
		["Stink Bomb", "Dizzy and disgusted", K.BOMB, R.COMMON, 5, 0.0, E.DIZZY, 2.0, 2.6, 0.0, 1, false, 0, 0.2, Color(0.6, 0.75, 0.15)],
		["Spring Boxing Glove", "Super punches. Kick still works", K.MELEE, R.RARE, 20, 11.0, E.LAUNCH, 0.0, 0.5, 0.0, 5, false, 0, 0.4, Color(1.0, 0.15, 0.2)],
		["Water Balloon", "Splash", K.BOMB, R.COMMON, 5, 4.0, E.NONE, 0.0, 1.9, 0.0, 1, false, 0, 0.0, Color(0.2, 0.55, 1.0)],
		["Fake Item Box", "Leave it for someone curious", K.TRAP, R.RARE, 15, 8.0, E.LAUNCH, 0.0, 0.8, 0.0, 1, false, 0, 0.0, Color(0.95, 0.7, 0.1)],
		["Healing Potion", "Use: +25 HP", K.CONSUME, R.COMMON, 0, 0.0, E.HEAL, 0.0, 0.4, 0.0, 1, false, 25, 0.3, Color(1.0, 0.3, 0.45)],
		["Speed Boost", "Use: run faster", K.CONSUME, R.COMMON, 0, 0.0, E.SPEED, 6.0, 0.4, 0.0, 1, false, 0, 0.3, Color(0.2, 0.9, 1.0)],
		["Shield", "Use: soaks up 40 damage", K.CONSUME, R.RARE, 0, 0.0, E.SHIELD, 8.0, 0.4, 0.0, 1, false, 40, 0.3, Color(0.3, 0.45, 1.0)],
		["Team Healing Bomb", "+15 HP to you and nearby teammates", K.TEAM_HEAL, R.RARE, 0, 0.0, E.HEAL, 0.0, 3.5, 0.0, 1, false, 15, 0.2, Color(0.4, 1.0, 0.6)],
		["Invincibility", "Use: brief immunity", K.CONSUME, R.LEGENDARY, 0, 0.0, E.INVINCIBLE, 4.0, 0.4, 0.0, 1, false, 0, 0.3, Color(1.0, 0.8, 0.1)],
	]
	for i in t.size():
		var a: Array = t[i]
		var d := ItemDef.new()
		d.id = i + 1
		var keys := ["title", "hint", "kind", "rarity", "damage", "knockback", "effect", "effect_time", "radius", "fuse", "uses", "heavy", "amount", "bounce", "color"]
		for k in keys.size():
			d.set(keys[k], a[k])
		ResourceSaver.save(d, "res://data/items/%s.tres" % Defs.ITEM_FILES[i])
	print("wrote balance and %d items" % t.size())
	quit()

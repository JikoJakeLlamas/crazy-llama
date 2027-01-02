extends Node
## Plays through the menus with real clicks: room, match, results, and everything that can be pressed afterwards.
## A click lands where a finger would, so a button that is covered by something else counts as broken.
##   web     against bots, as in a browser
##   lan     the host of a Wi-Fi room, with a guest who comes and goes
##   online  first the host of a room and then a guest, on the server of another process: server <seconds>. See run-ui-test.sh
const SECONDS := 2.0       # of a round
const PORT := 7811
var mode := ""
var fails := 0
var checks := 0
var clicks := 0
var app: App

func ok(c: bool, what: String) -> void:
	checks += 1
	if not c: fails += 1; print("  FAIL: ", what)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	mode = args[0]
	var web := mode == "web"
	Net.web = web
	Settings.frozen = true
	Defs.bal.round_time = SECONDS
	Defs.bal.overtime = 1.0
	Defs.bal.countdown = 1.0
	if mode == "server": await _server(float(args[1])); return
	Settings.data.server = "ws://127.0.0.1:%d" % (PORT + 1)
	get_window().size = Vector2i(1280, 720)
	app = App.new()
	add_child(app)
	Settings.data.name = "Tester"
	app.home()
	await wait(3)
	await _home()
	await _open_room(web)
	await _room("before a match")
	for n in 2:
		await _match()
		await _after(n)
	await _match()
	await click("Return to lobby")
	await _room("after three matches")
	if mode == "lan": await _guest()
	if mode == "online": await _second()
	await _leave()
	await _leave_match(web)
	if mode != "online": _lost_seat()
	print("ui %s: %d checks, %d clicks, %d failed" % [mode, checks, clicks, fails])
	Net.close()
	app.queue_free()
	await wait(3)
	get_tree().quit(1 if fails else 0)

func wait(frames: int) -> void:
	for i in frames: await get_tree().process_frame

## At most `most` seconds.
func until(c: Callable, what: String, most := 25.0) -> void:
	var t := Time.get_ticks_msec()
	while not c.call():
		if Time.get_ticks_msec() - t > most * 1000.0: ok(false, "waited in vain: " + what); return
		await wait(1)

func buttons() -> Array:
	return app.root.find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree() and not b.disabled and not b.is_queued_for_deletion())

func called(b: Button) -> String:
	return b.get_node("pair/words").text if b.has_node("pair") else b.text

func find(what: String) -> Button:
	for b: Button in buttons():
		if called(b) == what or b.name == what: return b
	return null

func click(what: String) -> void:
	var b := find(what)
	ok(b != null, "%s: no button %s" % [app.screen, what])
	if b: await hit(b, what)

## The square with an arrow at the top left.
func click_back() -> void:
	await hit(buttons().filter(func(b): return b.global_position.y < 100 and b.global_position.x < 120)[0], "back")

func hit(b: Button, what: String) -> void:
	var p: Node = b.get_parent()
	while p and not p is ScrollContainer: p = p.get_parent()
	if p: p.ensure_control_visible(b)
	await wait(2)
	if not is_instance_valid(b) or b.is_queued_for_deletion(): b = find(what)      # the lobby was drawn again meanwhile
	if not b: ok(false, "%s: %s is gone" % [app.screen, what]); return
	var heard := [false]
	b.pressed.connect(func(): heard[0] = true)
	var where := app.screen
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		e.position = b.get_global_rect().get_center() if is_instance_valid(b) else Vector2.ZERO
		e.global_position = e.position
		get_viewport().push_input(e, true)
	clicks += 1
	ok(heard[0], "%s: the click on %s does not arrive" % [where, what])
	await wait(3)

## Every button of a screen except those that lead away.
func sweep(except: Array) -> void:
	var n := buttons().size()
	for i in n:
		var now := buttons()
		if i >= now.size(): break
		var b: Button = now[i]
		if called(b) in except or b.global_position.y < 80: continue
		await hit(b, "%s '%s' %s" % [b.name, called(b), b.global_position])

func _home() -> void:
	for s in [["My Character", "characters"], ["Tester", "characters"]]:
		await _open_card(s[0])
		ok(app.screen == s[1], "%s opens %s" % [s[0], app.screen])
		await click_back()
		ok(app.screen == "home", "and back")

	# the two at the top right, and everything inside
	for i in 2:
		var top := buttons().filter(func(b): return b.global_position.y < 100 and b.global_position.x > 640 and called(b) == "")
		await hit(top[i], "top right %d" % i)
		ok(app.screen == ["howto", "settings"][i], "opens %s" % app.screen)
		if i == 0:
			for t in ["Controls", "Items", "Rules"]: await click(t)
		else:
			await sweep(["Place, size, opacity"])
			await click("Place, size, opacity")
			ok(app.root.has_node("controls"), "the editor of the touch controls")
			for b in ["Reset", "DONE"]: await click(b)
			ok(not app.root.has_node("controls") and find("Place, size, opacity") != null, "and back in the settings")
		await click_back()
		ok(app.screen == "home", "back home")

## Cards have their words in labels.
func _open_card(words: String) -> void:
	for b: Button in buttons():
		if called(b) == words or b.find_children("*", "Label", true, false).any(func(l): return l.text == words): await hit(b, words); return
	ok(false, "no card " + words)

func _open_room(web: bool) -> void:
	await _open_card("Play Bots" if web else "PLAY ONLINE" if mode == "online" else "Local Wi-Fi")
	if mode == "online": await until(func(): return Net.online(), "the server"); await click("CREATE ROOM")
	elif not web: await click("CREATE LAN ROOM")
	ok(app.screen == "create", "room setup")
	await click("CREATE")
	await until(func(): return app.screen == "lobby", "the room")
	await answer()
	ok(app.screen == "lobby", "in the room")
	ok(app.cfg.name == "%s's room" % Settings.data.name, "named after the player: %s" % app.cfg.name)

## The lobby and everything that opens from it.
func _room(when: String) -> void:
	print("  %5.1f s  %s" % [Time.get_ticks_msec() / 1000.0, when])
	ok(app.screen == "lobby", when + ": in the lobby")
	var code: String = Net.room.code
	for way in ["DONE", "back", "escape"]:
		await click("Customize")
		ok(app.screen == "characters" and app.stage.preview != null, when + ": Customize opens")
		if way == "DONE":
			await sweep(["DONE"])
			ok(app.screen == "characters", when + ": still there after every button")
			var was: int = Settings.data.avatar
			await click("HairNext")
			ok(Settings.data.avatar != was and app.stage.preview.chr == Settings.data.avatar, when + ": another hairdo")
			var e: LineEdit = app.root.find_child("Name", true, false)
			e.text = "Juan"; e.text_changed.emit(e.text)
		match way:
			"DONE": await click("DONE")
			"back": await click_back()
			"escape": app.back(); await wait(3)
		ok(app.screen == "lobby", "%s: %s leads back to the lobby, not %s" % [when, way, app.screen])
		ok(Net.room.get("code", "") == code, when + ": still the same room")
		if app.screen != "lobby": app.lobby(); await wait(3)
	await answer()
	var me := mine()
	ok(me.name == "Juan" and me.chr == Settings.data.avatar, when + ": the room knows the new name and look")
	if Net.room.host != Net.room.me: return
	# settings of the room: back changes nothing, SAVE does
	var arena: int = Net.room.cfg.arena
	await click("Room settings")
	await click("Arena%d" % ((arena + 1) % 5))
	await click_back()
	ok(app.screen == "lobby" and Net.room.get("code", "") == code, "%s: back from the room settings leads to %s" % [when, app.screen])
	if app.screen != "lobby": return
	ok(Net.room.cfg.arena == arena, when + ": and changes nothing")
	await click("Room settings")
	await sweep(["SAVE", "Private"])
	await click("Teams"); await click("1v1"); await click("One"); await click("Come back"); await click("Easy")
	await click("Arena%d" % ((arena + 1) % 5))
	await click("SAVE")
	await answer()
	ok(app.screen == "lobby" and Net.room.cfg.arena == (arena + 1) % 5 and Net.room.cfg.size_a == 1, when + ": SAVE saves")
	await until(func(): return find("Join this team") != null, "the other team")
	await click("Join this team")
	await answer()
	ok(app.screen == "lobby", when + ": another team")

func _match() -> void:
	print("  %5.1f s  match" % (Time.get_ticks_msec() / 1000.0))
	if Net.room.host == Net.room.me:
		await until(func(): return Net.room.members.all(func(m): return m.ready or m.peer == Net.room.me), "the guest")
		await wait(3)
		await click("START" if app.screen == "lobby" else "REMATCH")
	else: await click("READY" if app.screen == "lobby" else "REMATCH")
	await until(func(): return app.screen == "game", "the match")
	await until(func(): return app.loading == null, "the end of loading", 60.0)
	# the pause menu
	app._ask_leave(); await wait(2)
	await click("KEEP PLAYING")
	ok(app.screen == "game", "goes on")
	await until(func(): return app.screen == "results", "the results", 40.0)
	await wait(5)
	await until(func(): return buttons().any(func(b): return called(b).begins_with("REMATCH")), "REMATCH", 5.0)
	ok(find("Return to lobby") != null and find("Leave") != null, "the buttons under the results")

func _after(n: int) -> void:
	if n == 0: return          # the next one starts from the results
	await click("Return to lobby")
	await _room("after match %d" % (n + 1))

## Somebody else comes, gets ready and goes, while the host is busy in other screens.
func _guest() -> void:
	var s := Net.server
	s.receive(77, Net.C2S.HELLO, {"v": Defs.VERSION, "name": "Guest", "token": ""})
	await click("Room settings")
	var size_ := find("3v3")
	await hit(size_, "3v3")
	s.receive(77, Net.C2S.JOIN, {"code": Net.room.code, "pass": Net.room.cfg.pass})
	await wait(3)
	ok(Net.room.members.size() == 2, "the guest is in")
	ok(app.screen == "edit" and app.cfg.size_a == 3, "the room settings stay open, %s" % app.screen)
	await click("SAVE")
	ok(app.screen == "lobby" and Net.room.cfg.size_a == 3, "and are saved")
	await click("Customize")
	s.receive(77, Net.C2S.SET, {"ready": true})
	await wait(3)
	ok(app.screen == "characters", "Customize stays open too")
	await click("DONE")
	ok(app.screen == "lobby" and Net.room.members[1].ready, "the lobby shows the news")
	s.receive(77, Net.C2S.LEAVE, null)
	await wait(3)
	ok(Net.room.members.size() == 1, "the guest has left")

func _leave() -> void:
	if app.screen != "lobby": return
	await hit(buttons().filter(func(b): return b.global_position.y < 100 and b.global_position.x < 120)[0], "leave")
	await answer()
	ok(app.screen == ("online" if mode == "online" else "home") and Net.room.is_empty(), "left the room, %s" % app.screen)

## Leaving from the results, and in the middle of a match.
func _leave_match(web: bool) -> void:
	var place := "online" if mode == "online" else "home"
	for how in ["results", "pause"]:
		if mode == "online":
			await click("CREATE ROOM"); await click("CREATE")
			await until(func(): return app.screen == "lobby", "the room")
			await until(func(): return Net.room.members.size() == 2, "the guest")
		else: await _open_room(web)
		if how == "results": await _match()
		else:
			await until(func(): return Net.room.members.all(func(m): return m.ready or m.peer == Net.room.me), "the guest")
			await wait(3)
			await click("START")
			await until(func(): return app.screen == "game", "the match")
			await until(func(): return app.loading == null, "the end of loading", 60.0)
			await click_back()          # the pause button is in the same corner
			ok(app.root.has_node("ask"), "the pause menu")
		await click("Leave")
		await answer()
		ok(app.screen == place and Net.room.is_empty() and app.game == null, "Leave from the %s leads to %s" % [how, app.screen])

## What the server of another process needs to answer.
func answer() -> void:
	if mode == "online": await get_tree().create_timer(0.25).timeout
	await wait(3)

func mine() -> Dictionary:
	for m in Net.room.members: if m.peer == Net.room.me: return m
	return {}

## The line breaks in the lobby. The guest is still there and becomes the host, and we come back as a guest.
func _second() -> void:
	var code: String = Net.room.code
	await click("Customize")
	Net._on_lost("Test")
	await until(func(): return Net.online() and app.screen == "lobby", "the way back into the room", 10.0)
	await answer()
	ok(Net.room.get("code", "") == code and Net.room.host != Net.room.me, "in the same room, as a guest")
	ok(mine().name == "Juan" and mine().chr == Settings.data.avatar, "with the same name and look")
	await _room("as a guest")
	await _match()
	await _match()
	await click("Return to lobby")
	await _room("as a guest after two matches")

## The server for "online". A player of its own sits down in every room, is always ready, and starts when it is the host.
func _server(secs: float) -> void:
	Net.host(PORT, 64, 5, false, PORT + 1)
	var s := Net.server
	s.receive(77, Net.C2S.HELLO, {"v": Defs.VERSION, "name": "Guest", "token": ""})
	var alone := 0
	for i in int(secs * 10):
		await get_tree().create_timer(0.1).timeout
		for code in s.rooms:
			var r: RoomServer.Room = s.rooms[code]
			var me := s._member(r, 77)
			if not me: s.receive(77, Net.C2S.JOIN, {"code": code, "pass": r.cfg.pass})
			elif r.members.size() == 1:
				alone += 1          # waits some seconds for the other to come back
				if alone > 80: alone = 0; s.receive(77, Net.C2S.LEAVE, null); break
			elif r.sim: s.receive(77, Net.C2S.LOADED, null)
			elif not me.ready: s.receive(77, Net.C2S.SET, {"ready": true})
			elif s._host(r) == 77 and r.members.all(func(m): return m.ready): s.receive(77, Net.C2S.START, null)
	get_tree().quit()

## The connection broke in the lobby. The server has given the seat away, which a new token tells.
func _lost_seat() -> void:
	var heard := []
	var f := func(why): heard.append(why)
	Net.room_left.connect(f)
	app.lan = true
	Net.my_peer = 0
	Net.token = "a".repeat(32)
	Net.room = {"code": "ABCDE", "cfg": {"pass": ""}, "members": []}
	Net._handle(Net.S2C.WELCOME, {"token": "a".repeat(32)})
	ok(heard.is_empty() and not Net.room.is_empty(), "the same seat")
	Net._handle(Net.S2C.WELCOME, {"token": "b".repeat(32)})
	ok(heard.size() == 1 and Net.room.is_empty(), "the seat is gone, and the player is told")
	Net.room_left.disconnect(f)

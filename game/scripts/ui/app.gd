class_name App
extends Node
## Screens and navigation. The game itself lives in GameView, networking in the Net autoload.
var ui := CanvasLayer.new()
var root: Control
var stage: Stage
var game: GameView
var finder: LanFinder
var screen := ""
var cfg := {"name": "", "public": true, "pass": "", "ffa": false, "elimination": false, "bots": true, "best_of": 1, "arena": 0, "size_a": 5, "size_b": 5, "ffa_size": 20, "difficulty": 1}
var lan := false
var last_result := {}
var toast: Label
var loading: Loading      # between START and the countdown
var _pending_code := ""
var _own_name := ""       # the name this device gave the room
var _list_box: VBoxContainer
var _status: Label
var _timer := Timer.new()

func _ready() -> void:
	Settings.load_all()
	Settings.apply(get_viewport())
	_fit()
	get_window().size_changed.connect(_fit)
	get_tree().set_auto_accept_quit(true)
	get_tree().quit_on_go_back = false
	add_child(ui)
	ui.layer = 5
	var top := CanvasLayer.new()
	top.layer = 20
	add_child(top)
	toast = Ui.label("", 19, Color.WHITE, true)
	toast.theme = Ui.theme()
	toast.modulate.a = 0.0
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_theme_stylebox_override("normal", Ui.box(Color(0.075, 0.06, 0.155, 0.95), 24, Ui.GOLD, 11, 26))
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 60)
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	top.add_child(toast)
	add_child(_timer)
	_timer.wait_time = 3.0
	_timer.timeout.connect(func(): if screen == "online" and Net.online(): Net.request(Net.C2S.LIST))
	_timer.start()
	Net.connected.connect(_on_connected)
	Net.connection_lost.connect(_on_lost)
	Net.rooms_listed.connect(_on_rooms)
	Net.room_updated.connect(_on_room)
	Net.room_locked.connect(_ask_pass)
	Net.room_left.connect(func(why):
		if why != "": say(why)
		if lan: home()
		else: online())
	Net.failed.connect(func(m):
		say(m)
		_stop_loading()
		if screen == "saving": screen = "edit")
	Net.match_started.connect(_on_match)
	home()
	await _drawn(3)
	Loading.page_done()

## The game is as large as its window: everything grows and shrinks with it. The result is the size of the window in
## units, where a normal button is 48 high. Normally the height is 720 units. Two exceptions keep things readable: a very low
## window (a phone) has only 560, and a narrow one (half a screen) is measured by its width, 960 units.
static func units(window: Vector2) -> Vector2i:
	var per := minf(window.y / clampf(window.y * 1.4, 560.0, 720.0), window.x / 960.0)
	return Vector2i(maxi(1, roundi(window.x / per)), maxi(1, roundi(window.y / per)))

func _fit() -> void:
	var w := get_window()
	if w.size.x < 1 or w.size.y < 1: return
	var scale := DisplayServer.screen_get_scale(w.current_screen) if DisplayServer.get_name() != "headless" else 1.0
	var base := units(Vector2(w.size) / maxf(0.25 if OS.has_feature("web") else 1.0, scale))
	if w.content_scale_size != base: w.content_scale_size = base

func _process(_dt: float) -> void:
	var fps := Settings.pace(loading != null, game != null)
	if Engine.max_fps != fps: Engine.max_fps = fps

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST: back()

func _unhandled_key_input(e: InputEvent) -> void:
	if e.pressed and e.keycode == KEY_ESCAPE: back()

func back() -> void:
	if loading: return
	if screen != "game" and root.has_node("ask"): _close_ask(); return
	if root.has_node("controls"): root.get_node("controls").close(); return
	match screen:
		"home": if not Net.web: get_tree().quit()
		"game": _ask_leave()
		"lobby", "results": _leave_room()
		"create": home() if Net.web and lan else lan_screen() if lan else online()
		"edit", "saving": lobby()
		"characters": _enter_room() if not Net.room.is_empty() else home()
		_: home()

func say(m: String) -> void:
	toast.text = m
	toast.modulate.a = 1.0
	var t := create_tween()
	t.tween_interval(2.6)
	t.tween_property(toast, "modulate:a", 0.0, 0.5)

# ---------------------------------------------------------------- plumbing

func _screen(name_: String, backdrop: String) -> Control:
	if not name_ in ["game", "lobby", "results"]: _stop_loading()
	var same := screen == name_ and backdrop == "keep"
	screen = name_
	_list_box = null
	_status = null
	if root: root.queue_free()
	root = MarginContainer.new()
	root.theme = Ui.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var safe := _notch()
	for i in 4: root.add_theme_constant_override("margin_" + ["left", "top", "right", "bottom"][i], [40, 24, 40, 24][i] + safe[i])
	ui.add_child(root)
	if not same:
		root.modulate.a = 0.0
		root.create_tween().tween_property(root, "modulate:a", 1.0, 0.16)
	if backdrop != "keep":
		if stage: stage.queue_free()
		stage = null
		if backdrop != "":
			stage = Stage.new()
			add_child(stage)
			match backdrop:
				"title": stage.title()
				"character": stage.character(Settings.data.avatar)
				"lobby": stage.lobby()
				"results": stage.results(last_result)
	if name_ != "game" and game:
		game.queue_free()
		game = null
	if name_ != "game": Sfx.music("music_menu")
	return root

## Room taken by a notch or rounded corners: left, top, right, bottom.
func _notch() -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0]
	if OS.has_feature("mobile"):
		var s := Rect2(DisplayServer.get_display_safe_area())
		var w := Vector2(DisplayServer.window_get_size())
		if s.size.x > 0.0 and w.x > 0.0:
			var k := get_viewport().get_visible_rect().size / w
			out = [int(s.position.x * k.x), int(s.position.y * k.y), int((w.x - s.end.x) * k.x), int((w.y - s.end.y) * k.y)]
			for i in 4: out[i] = maxi(0, out[i])
	return out

func _header(text: String, right: Control = null) -> HBoxContainer:
	var h := Ui.row([Ui.square("back", back, "back"), Ui.grow(Ui.title(text, 34))], 18)
	if right: h.add_child(right)
	return h

func _gap(w: float, h := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	return c

func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

func _stop_finder() -> void:
	if finder:
		finder.queue_free()
		finder = null

# ---------------------------------------------------------------- title

func home() -> void:
	_stop_finder()
	Net.close()
	lan = false
	var r := _screen("home", "title")
	var words: Array[Label] = [Ui.title("RIOT", 92, Ui.GOLD), Ui.title("RUMBLE", 92)]
	var logo := Control.new()
	logo.custom_minimum_size = Vector2(430, 196)
	for i in 2:
		logo.add_child(words[i])
		words[i].position = Vector2(i * 26 - 4, i * 80 - 18)
	var me := Settings.data
	var menu := Ui.col([logo, _spacer(),
		Ui.card("globe", "PLAY ONLINE", "Rooms for up to 20 players", Ui.GOLD, online, true),
		Ui.row([Ui.grow(Ui.card("bot", "Play Bots", "Just you", Ui.GLASS, _web_room) if Net.web else Ui.card("wifi", "Local Wi-Fi", "No internet needed", Ui.GLASS, lan_screen)), Ui.grow(Ui.card("person", "My Character", "Change your look", Ui.GLASS, characters))], 12),
		_gap(0, 6)], 12)
	menu.custom_minimum_size.x = 470
	menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	r.add_child(menu)
	# Top right: who you are, help, settings.
	var chip := Ui.button(me.name, Ui.PANEL, func(): characters(); (root.find_child("Name", true, false) as LineEdit).grab_focus.call_deferred(), 18, 0, "edit")
	chip.custom_minimum_size.y = 52
	var bar := Ui.row([chip, Ui.square("help", how_to, "click", Ui.PANEL), Ui.square("sliders", settings, "click", Ui.PANEL)], 10)
	if Net.web and JavaScriptBridge.eval("document.fullscreenEnabled === true && !matchMedia('(pointer: coarse)').matches", true): bar.add_child(Ui.square("full", _full_screen, "click", Ui.PANEL))
	bar.name = "bar"
	bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	r.add_child(bar)
	var v := Ui.label("v%s" % ProjectSettings.get_setting("application/config/version"), 14, Color(1, 1, 1, 0.7))
	v.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.size_flags_vertical = Control.SIZE_SHRINK_END
	r.add_child(v)
	# The two words slam in from the side, then the llama has its say.
	for i in 2:
		var l := words[i]
		var x := l.position.x
		l.position.x = x - 620
		var t := l.create_tween()
		t.tween_interval(0.05 + i * 0.12)
		t.tween_property(l, "position:x", x, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Sfx.personal("logo", 0.0, 0.0)
	get_tree().create_timer(1.3).timeout.connect(func(): if screen == "home": Sfx.personal("llama"))

func _full_screen() -> void:
	var on := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if on else DisplayServer.WINDOW_MODE_FULLSCREEN)

# ---------------------------------------------------------------- online

func online() -> void:
	lan = false
	_stop_finder()
	var r := _screen("online", "lobby")
	var code := LineEdit.new()
	code.placeholder_text = "ROOM CODE"
	code.max_length = 5
	code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code.custom_minimum_size = Vector2(180, 52)
	_status = Ui.label("", 18, Ui.MUTED, false, true)
	_list_box = Ui.col([], 8)
	var right := Ui.col([Ui.primary("CREATE ROOM", create_room, "plus", 23, 270), _gap(0, 8), Ui.field("Join with a room code", code),
		Ui.button("Join", Ui.GLASS, func(): Net.request(Net.C2S.JOIN, code.text), 20), _spacer(), Ui.label("Playing alone? Create a room and leave the bots on.", 15, Ui.MUTED, false, true)])
	r.add_child(Ui.col([_header("PLAY ONLINE"), _expand(Ui.row([Ui.grow(Ui.panel(Ui.col([_status, Ui.scroll(_list_box)])), 2.4), Ui.panel(right)], 16))], 16))
	if Net.online():
		_status.text = "Rooms"
		Net.request(Net.C2S.LIST)
	else:
		_status.text = "Connecting..." if Net.web else "Connecting to %s..." % Settings.data.server
		Net.player_name = Settings.data.name
		Net.join(Net.web_address() if Net.web else Settings.data.server, Settings.data.port)

func _expand(c: Control) -> Control:
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

func _on_connected() -> void:
	if lan:
		if Net.server: Net.request(Net.C2S.CREATE, cfg)
		elif Net.room.is_empty(): Net.request(Net.C2S.JOIN if _pending_code != "" else Net.C2S.LIST, _pending_code if _pending_code != "" else null)
	elif screen == "online":
		if _status: _status.text = "Rooms"
		Net.request(Net.C2S.LIST)

func _on_lost(reason: String, retrying: bool) -> void:
	if retrying:
		if game: game.hud.note = "Connection lost. Reconnecting..."
		elif screen == "online" and _status: _status.text = "Waking up the server. This can take a minute..."
		else: say("Reconnecting...")
		return
	if screen == "online":
		if _status:
			_status.text = "%s.\nCheck your internet connection%s." % [reason, "" if Net.web else ", or the server address in Settings"]
			_list_box.add_child(Ui.button("Try again", Ui.GLASS, online, 19, 0, "again"))
		return
	var was_lan := lan
	home()
	say(reason if not was_lan else reason + ". Back to the menu")

func _on_rooms(list: Array) -> void:
	if lan:
		if list.is_empty(): say("No open room there"); return
		Net.request(Net.C2S.JOIN, list[0].code)
		return
	if not _list_box: return
	for c in _list_box.get_children(): c.queue_free()
	if list.is_empty(): _list_box.add_child(Ui.label("No rooms yet. Create the first one!", 20, Color.WHITE))
	for m in list:
		var b := _room_card(m.name, "%s, %s" % ["Royal Rumble" if m.ffa else "Teams", Defs.ARENAS[m.arena]], m, func(): Net.request(Net.C2S.JOIN, m.code))
		b.disabled = m.playing or m.players >= m.max
		_list_box.add_child(b)

## One room in a list: name, what is played, how full it is.
func _room_card(title: String, sub: String, m: Dictionary, cb: Callable) -> Button:
	var b := Ui.card("lock" if m.get("locked", false) else "play", title, sub + (", private" if m.get("locked", false) else ""), Ui.GLASS, cb)
	b.get_child(0).get_child(0).add_child(Ui.chip("Playing" if m.playing else "%d / %d" % [m.players, m.max], "people", Color(0, 0, 0, 0.3)))
	for n: Control in b.find_children("*", "Control", true, false): n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

# ---------------------------------------------------------------- local Wi-Fi

## Browsers cannot host or find rooms on the Wi-Fi. They get a match against bots, inside the page.
func _web_room() -> void:
	lan = true
	Net.close()
	cfg.bots = true
	create_room()

func lan_screen() -> void:
	if Net.web: _web_room(); return
	lan = true
	Net.close()
	_stop_finder()
	var r := _screen("lan", "lobby")
	var ip := LineEdit.new()
	ip.placeholder_text = "192.168.x.x"
	ip.custom_minimum_size = Vector2(190, 50)
	_status = Ui.label("Looking for rooms nearby...", 17, Ui.MUTED, false, true)
	_list_box = Ui.col([], 8)
	var guide := Ui.col([Ui.label("Play together without internet", 22)], 12)
	var n := 0
	for s in ["One phone turns on its hotspot, or everybody joins the same Wi-Fi router.", "The other phones connect to that Wi-Fi. No internet is needed.",
			"One player taps Create LAN room.", "Everyone else opens this screen, waits a moment and taps the room.", "Tap Ready. The host starts the match."]:
		n += 1
		var num := PanelContainer.new()
		num.add_theme_stylebox_override("panel", Ui.box(Ui.GOLD, 10, Color.TRANSPARENT, 0, 11))
		num.add_child(Ui.label(str(n), 19, Ui.INK, true))
		num.custom_minimum_size = Vector2(34, 30)
		num.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		guide.add_child(Ui.row([num, Ui.grow(Ui.label(s, 17, Color.WHITE, false, true))], 14))
	for s in ["Room not showing? Type the host's IP address, it is written in the host's lobby. If your phone asks to use the local network, allow it.",
			"Many phone hotspots accept only 5 to 10 devices. Use a Wi-Fi router for bigger groups. The host should keep the game open: if the host leaves, the match ends."]:
		guide.add_child(Ui.label(s, 15, Ui.MUTED, false, true))
	var join := Ui.button("Join", Ui.GLASS, func():
		if not ip.text.strip_edges().is_valid_ip_address(): say("That is not an IP address"); return
		_join_lan(ip.text.strip_edges(), Net.PORT, ""), 19, 100)
	var right := Ui.col([Ui.primary("CREATE LAN ROOM", create_room, "plus", 23), _gap(0, 2), _status, Ui.scroll(_list_box), Ui.field("Or type the host's IP address", Ui.row([Ui.grow(ip), join]))])
	r.add_child(Ui.col([_header("LOCAL WI-FI"), _expand(Ui.row([Ui.grow(Ui.panel(Ui.scroll(guide)), 1.25), Ui.grow(Ui.panel(right))], 16))], 16))
	finder = LanFinder.new()
	finder.found.connect(_on_lan_found)
	add_child(finder)
	if not finder.start_search(): _status.text = finder.error
	elif Net.local_addresses().is_empty(): _status.text = "This device is not connected to a Wi-Fi network yet."

func _on_lan_found(list: Array) -> void:
	if screen != "lan" or not _list_box: return
	for c in _list_box.get_children(): c.queue_free()
	if not list.is_empty(): _status.text = "Rooms nearby"
	for m in list:
		var b := _room_card(m.name, "On your Wi-Fi", m, func(): _join_lan(m.ip, m.port, m.code))
		b.disabled = m.playing
		_list_box.add_child(b)

func _join_lan(ip: String, port: int, code: String) -> void:
	_pending_code = code
	Net.player_name = Settings.data.name
	say("Joining...")
	Net.join(ip, port, true)

# ---------------------------------------------------------------- room setup

func create_room() -> void:
	if not lan and not Net.online(): say("Not connected yet"); return
	# The room is called after the player, unless the player has given it another name.
	if cfg.name == "" or cfg.name == _own_name: cfg.name = "%s's room" % Settings.data.name
	_own_name = cfg.name if cfg.name == "%s's room" % Settings.data.name else ""
	_config_screen("PLAY AGAINST BOTS" if Net.web and lan else "CREATE ROOM", "CREATE", func():
		if lan:
			_stop_finder()
			Net.player_name = Settings.data.name
			var err := Net.host(Net.PORT, 19, 1, true)
			if err: say("Could not open the room. Is another game already hosting on this device?"); return
			if Net.web: return
			finder = LanFinder.new()
			add_child(finder)
			if not finder.start_host(): say(finder.error)
		else: Net.request(Net.C2S.CREATE, cfg))

func _config_screen(title: String, action: String, done: Callable) -> void:
	var r := _screen("create" if Net.room.is_empty() else "edit", "lobby")      # "edit": the settings of the room one is in
	var name_ := LineEdit.new()
	name_.text = cfg.name
	name_.max_length = 24
	name_.custom_minimum_size.y = 50
	name_.text_changed.connect(func(t): cfg.name = t)
	# The arenas as pictures.
	var arenas := Ui.row([], 12)
	var cards: Array[Button] = []
	var frame := func() -> void:
		for i in cards.size():
			cards[i].get_child(0).visible = i == cfg.arena
			cards[i].modulate = Color.WHITE if i == cfg.arena else Color(0.72, 0.7, 0.82)
	for i in Defs.ARENAS.size():
		var b := _arena_card(i, func(): cfg.arena = i; frame.call())
		cards.append(b)
		arenas.add_child(Ui.grow(b))
	frame.call()
	var modes := Ui.col([], 12)
	var fill := func(again: Callable) -> void:
		for c in modes.get_children(): c.queue_free()
		if cfg.ffa:
			modes.add_child(Ui.field("Players", Ui.stepper(cfg.ffa_size, 2, 20, func(v): cfg.ffa_size = v)))
			modes.add_child(Ui.label("Everyone for themselves. Most knockouts wins.", 15, Ui.MUTED, false, true))
		else:
			var sizes := [1, 3, 5, 10]
			modes.add_child(Ui.field("Team size", Ui.choice(sizes.map(func(n): return "%dv%d" % [n, n]), sizes.find(cfg.size_a) if cfg.size_a == cfg.size_b else -1, func(i): cfg.size_a = sizes[i]; cfg.size_b = sizes[i]; again.call(again))))
			var vs := Ui.title("VS", 20, Ui.GOLD)
			modes.add_child(Ui.row([Ui.grow(Ui.stepper(cfg.size_a, 1, 10, func(v): cfg.size_a = v; again.call(again), "Red ", Color(Defs.TEAM_COLORS[0], 0.85))), vs,
				Ui.grow(Ui.stepper(cfg.size_b, 1, 10, func(v): cfg.size_b = v; again.call(again), "Blue ", Color(Defs.TEAM_COLORS[1], 0.85)))], 12))
	fill.call(fill)
	var left := Ui.col([Ui.field("Room name", name_)], 12)
	if not (Net.web and lan): left.add_child(_who_can_join())
	for c in [Ui.field("Mode", Ui.choice(["Teams", "Royal Rumble"], int(cfg.ffa), func(i): cfg.ffa = i == 1; fill.call(fill))), modes]: left.add_child(c)
	var right := Ui.col([Ui.field("Rounds", Ui.choice(["One", "Best of 3", "Best of 5"], cfg.best_of / 2, func(i): cfg.best_of = [1, 3, 5][i])),
		Ui.field("After a knockout", Ui.choice(["Come back", "Out for good"], int(cfg.elimination), func(i): cfg.elimination = i == 1)),
		Ui.field("Bots in the empty places", Ui.choice(["Off", "Easy", "Normal", "Hard"], cfg.difficulty + 1 if cfg.bots else 0, func(i): cfg.bots = i > 0; if i: cfg.difficulty = i - 1))], 12)
	r.add_child(Ui.col([_header(title, Ui.primary(action, func(): if _pass_is_good(): done.call(), "check" if action == "SAVE" else "play", 23, 220)), arenas, _expand(Ui.row([Ui.grow(Ui.panel(Ui.scroll(left))), Ui.grow(Ui.panel(Ui.scroll(right)))], 16))], 14))

## Public, or private with a passcode that is shown to everybody in the room.
func _who_can_join() -> Control:
	var word := _pass_field(cfg.pass)
	word.text_changed.connect(func(t): cfg.pass = RoomServer.clean_pass(t))
	var lock := Ui.field("Passcode, 4 to 8 letters or digits", word)
	lock.visible = not cfg.public
	return Ui.col([Ui.field("Who can join", Ui.choice(["Public", "Private"], int(not cfg.public), func(i):
		cfg.public = i == 0
		if i == 1 and cfg.pass == "": cfg.pass = RoomServer.random_pass(); word.text = cfg.pass
		lock.visible = i == 1)), lock], 12)

func _pass_field(text := "") -> LineEdit:
	var e := LineEdit.new()
	e.name = "Passcode"
	e.text = text
	e.max_length = RoomServer.PASS_MOST
	e.custom_minimum_size.y = 50
	return e

func _pass_is_good() -> bool:
	if cfg.public or (Net.web and lan) or cfg.pass.length() >= RoomServer.PASS_LEAST: return true
	say("The passcode needs at least %d letters or digits" % RoomServer.PASS_LEAST)
	return false

## The room is private. It is asked for near the top, above the keyboard of a phone.
func _ask_pass(code: String, wrong: bool) -> void:
	if screen != "online" and screen != "lan": return
	var word := _pass_field()
	word.placeholder_text = "PASSCODE"
	word.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var go := func(_t := "") -> void:
		var w := RoomServer.clean_pass(word.text)
		if w == "": return
		_close_ask(false)
		Net.request(Net.C2S.JOIN, {"code": code, "pass": w})
	word.text_submitted.connect(go)
	_ask(Ui.col([Ui.title("PRIVATE ROOM", 28, Color.WHITE, true), Ui.label("Wrong passcode. Try again." if wrong else "Ask the host for the passcode.", 18, Ui.RED.lightened(0.35) if wrong else Ui.MUTED, true), word,
		Ui.row([Ui.grow(Ui.button("Cancel", Ui.GLASS, _close_ask, 20, 150, "", "back")), Ui.grow(Ui.primary("JOIN", go, "play", 21, 200))], 12)], 12), true)
	word.grab_focus.call_deferred()

## A question over the screen.
func _ask(content: Control, at_top := false) -> void:
	if root.has_node("ask"): root.get_node("ask").free()
	var dim := ColorRect.new()
	dim.name = "ask"
	dim.color = Color(0.03, 0.02, 0.09, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if at_top: middle.anchor_bottom = 0.56
	var p := Ui.panel(content)
	p.add_theme_stylebox_override("panel", Ui.box(Color(Ui.PANEL, 0.97), 22, Ui.LINE, 20))
	middle.add_child(p)
	dim.add_child(middle)
	# Outside the margins, so that the shade covers the whole screen.
	dim.top_level = true
	root.add_child(dim)

func _close_ask(given_up := true) -> void:
	if root.has_node("ask"):
		var a := root.get_node("ask")
		a.name = "asked"
		a.queue_free()
	if given_up and lan and screen == "lan": Net.close()     # it was connected only for this room

func _arena_card(i: int, cb: Callable) -> Button:
	var b := Ui.button("", Color(0, 0, 0, 0), cb, 18, 0, "", "select")
	b.name = "Arena%d" % i
	b.custom_minimum_size.y = 128
	b.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
	var mask := PanelContainer.new()
	mask.add_theme_stylebox_override("panel", Ui.box(Color.WHITE, 16))
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	var pic := TextureRect.new()
	pic.texture = Pictures.take("res://ui/arena_%d.webp" % i, false, false)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	mask.add_child(pic)
	var name_ := Ui.label(Defs.ARENAS[i], 17, Color.WHITE, true)
	name_.add_theme_font_override("font", Ui.font())
	name_.add_theme_stylebox_override("normal", Ui.box(Color(0.05, 0.03, 0.12, 0.74), 0, Color.TRANSPARENT, 4))
	name_.size_flags_vertical = Control.SIZE_SHRINK_END
	mask.add_child(name_)
	var ring := Panel.new()
	var line := Ui.box(Color(0, 0, 0, 0), 19, Ui.GOLD)
	line.set_border_width_all(4)
	line.set_expand_margin_all(4)
	ring.add_theme_stylebox_override("panel", line)
	for c in [ring, mask]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b.add_child(c)
	for c: Control in b.find_children("*", "Control", true, false): c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b

# ---------------------------------------------------------------- lobby

func _on_room(room: Dictionary) -> void:
	if room.is_empty(): return
	if screen in ["game", "characters", "edit"]: return      # the lobby shows the news later
	if screen == "results":
		_fill_results_buttons()
		return
	if screen == "lobby" or screen == "saving": lobby()
	else: _enter_room()

## Into the lobby, and the others see the name and the look of now.
func _enter_room() -> void:
	lobby()
	# After the screen change, because a LAN host receives the answer inside this call.
	Net.request(Net.C2S.SET, {"chr": Settings.data.avatar, "name": Settings.data.name})

func lobby() -> void:
	var room := Net.room
	if room.is_empty(): home(); return
	var r := _screen("lobby", "lobby" if screen != "lobby" else "keep")
	cfg = room.cfg.duplicate()
	var c: Dictionary = room.cfg
	var host: bool = room.host == room.me
	var mine := {}
	for m in room.members: if m.peer == room.me: mine = m
	var share := "Code  %s" % room.code
	if lan: share = "IP  %s" % (", ".join(Net.local_addresses()) if Net.server and not Net.local_addresses().is_empty() else "connected") if Net.server else "Connected to host"
	if Net.web and lan: share = "Against bots"
	var facts := HFlowContainer.new()       # a second line in a narrow window
	for k in ["h_separation", "v_separation"]: facts.add_theme_constant_override(k, 8)
	for f in [Ui.chip(Defs.ARENAS[c.arena], "globe"), Ui.chip("Royal Rumble" if c.ffa else "%d v %d" % [c.size_a, c.size_b], "people"), Ui.chip("One round" if c.best_of == 1 else "Best of %d" % c.best_of, "again")]: facts.add_child(f)
	if not c.get("public", true) and not (Net.web and lan): facts.add_child(Ui.chip("Passcode  %s" % c.pass, "lock"))
	if c.elimination: facts.add_child(Ui.chip("Out for good", "exit"))
	facts.add_child(Ui.chip(["Easy", "Normal", "Hard"][c.difficulty] + " bots" if c.bots else "No bots", "bot"))
	var lists := Ui.row([], 16)
	for t in (1 if c.ffa else 2):
		var here: Array = room.members.filter(func(m): return c.ffa or m.team == t)
		var size: int = c.ffa_size if c.ffa else [c.size_a, c.size_b][t]
		var tint: Color = Ui.GOLD if c.ffa else Defs.TEAM_COLORS[t]
		var top := Ui.row([Ui.grow(Ui.title("PLAYERS" if c.ffa else ["RED TEAM", "BLUE TEAM"][t], 24)), Ui.chip("%d / %d" % [here.size(), size], "people", Color(0, 0, 0, 0.3))])
		var people := GridContainer.new()
		people.columns = 2 if c.ffa else 1
		people.add_theme_constant_override("h_separation", 12)
		people.add_theme_constant_override("v_separation", 8)
		for m in here: people.add_child(Ui.grow(_player_row(m, m.peer == room.me, m.peer == room.host, tint)))
		var box := Ui.col([top, Ui.scroll(people)], 12)
		if here.size() < size: box.add_child(Ui.label(("%d bots will join" if c.bots else "%d more can join") % (size - here.size()), 15, Ui.MUTED))
		if not c.ffa and mine.get("team", 0) != t: box.add_child(Ui.button("Join this team", Color(Defs.TEAM_COLORS[t], 0.9), func(): Net.request(Net.C2S.SET, {"team": t}), 18))
		lists.add_child(Ui.grow(Ui.panel(box, tint)))
	var buttons := Ui.row([Ui.button("Customize", Ui.GLASS, characters, 20, 0, "person")], 12)
	if host: buttons.add_child(Ui.button("Room settings", Ui.GLASS, func(): _config_screen("ROOM SETTINGS", "SAVE", func(): screen = "saving"; Net.request(Net.C2S.CONFIG, cfg)), 20, 0, "sliders"))
	buttons.add_child(Ui.grow(_gap(0)))
	if host: buttons.add_child(Ui.primary("START", _start_match, "play", 27, 330))
	else:
		var set_ := func(): Net.request(Net.C2S.SET, {"ready": not mine.get("ready", false)})
		buttons.add_child(Ui.button("Not ready", Ui.GLASS, set_, 22, 330) if mine.get("ready", false) else Ui.primary("READY", set_, "check", 27, 330))
	r.add_child(Ui.col([Ui.row([Ui.square("exit", _leave_room, "back"), Ui.grow(Ui.title(c.name, 34)), Ui.chip(share, "wifi" if lan and not Net.web else "globe")], 18), facts, _expand(lists), buttons], 14))

func _player_row(m: Dictionary, me: bool, host: bool, tint: Color) -> Control:
	var face := PanelContainer.new()
	face.add_theme_stylebox_override("panel", Ui.box(Color(tint, 0.9), 13, Color.TRANSPARENT, 8))
	face.add_child(Ui.picture("crown" if host else "person", 24, Ui.INK if tint.get_luminance() > 0.55 else Color.WHITE))
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var words := Ui.col([Ui.label(m.name + (" (you)" if me else ""), 19), Ui.label(Avatar.title(m.chr), 14, Ui.MUTED)], -3)
	var state := Ui.chip("Host", "", Color(Ui.GOLD, 0.95), Ui.INK) if host else Ui.chip("Ready", "", Color(Ui.GREEN, 0.95), Ui.INK) if m.ready else Ui.chip("Waiting", "", Color(1, 1, 1, 0.08), Ui.MUTED)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Ui.box(Color(1, 1, 1, 0.13 if me else 0.06), 16, Ui.LINE if me else Color.TRANSPARENT, 7, 10))
	p.add_child(Ui.row([face, Ui.grow(words), state], 12))
	return p

func _leave_room() -> void:
	if lan: home(); return
	Net.request(Net.C2S.LEAVE)
	if not Net.online(): home()

# ---------------------------------------------------------------- customize your character

func characters() -> void:
	var r := _screen("characters", "character")
	var look := [Settings.data.avatar]
	var refresh := []                 # one callable per row, shows the current choice
	var set_look := func(c: int, slot: int) -> void:
		look[0] = c
		Settings.data.avatar = c
		Settings.save_all()
		stage.preview.set_character(c, true)
		stage.preview.squash()
		stage.closeup(slot in [Avatar.HAIR, Avatar.EYES, Avatar.NOSE, Avatar.BROWS, Avatar.MOUTH])
		for f in refresh: f.call()
	var change := func(slot: int, value: int) -> void: set_look.call(Avatar.with(look[0], slot, value), slot)
	# Turning the preview: drag anywhere beside the panel.
	var drag := Control.new()
	drag.set_anchors_preset(Control.PRESET_FULL_RECT)
	var fingers := {}
	drag.gui_input.connect(func(e: InputEvent):
		if e is InputEventScreenTouch:
			if e.pressed: fingers[e.index] = e.position
			else: fingers.erase(e.index)
		elif e is InputEventScreenDrag:
			if fingers.size() == 2 and fingers.has(e.index):
				var was: float = fingers.values()[0].distance_to(fingers.values()[1])
				fingers[e.index] = e.position
				stage.zoom_by(maxf(1.0, was) / maxf(1.0, fingers.values()[0].distance_to(fingers.values()[1])))
			else: stage.turn(e.relative.x * 0.011)
		elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and e.device != InputEvent.DEVICE_ID_EMULATION: stage.turn(e.relative.x * 0.011)
		elif e is InputEventMagnifyGesture: stage.zoom_by(1.0 / clampf(e.factor, 0.5, 2.0))
		elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]: stage.zoom_by(0.92 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.92))
	r.add_child(drag)
	var called := _row_name(0)
	called.text = "Name"
	var rows := Ui.col([Ui.row([called, Ui.grow(_name_field())], 8)], 7)
	var genders: Array[Button] = []
	for g in 2:
		var b := Ui.button(Avatar.NAMES[g][0][g], Ui.GLASS, func(): change.call(Avatar.GENDER, g), 19, 0, "", "select")
		genders.append(b)
	rows.add_child(Ui._track(Ui.row(genders.map(func(b): return Ui.grow(b)), 4)))
	refresh.append(func():
		for g in 2: Ui.paint(genders[g], Ui.GOLD if Avatar.pick(look[0], Avatar.GENDER) == g else Color(1, 1, 1, 0), 11))
	var skins := Ui.row([_row_name(Avatar.SKIN)], 8)
	for i in 4:
		var b := Ui.button("", Avatar.SKIN_COLORS[i], func(): change.call(Avatar.SKIN, i), 20, 0, "check", "select")
		b.name = "Skin%d" % i
		skins.add_child(Ui.grow(b))
		refresh.append(func(): b.icon = Icons.tex("check") if Avatar.pick(look[0], Avatar.SKIN) == i else null)
	rows.add_child(skins)
	for slot in [Avatar.HAIR, Avatar.BODY, Avatar.EYES, Avatar.NOSE, Avatar.BROWS, Avatar.MOUTH]:
		var value := Ui.label("", 18, Color.WHITE, true)
		value.add_theme_font_override("font", Ui.font())
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.clip_text = true
		var arrows := []
		for by in [-1, 1]:
			var b := Ui.button("", Ui.GLASS, func(): change.call(slot, Avatar.pick(look[0], slot) + by), 18, 56, "back" if by < 0 else "next", "select")
			b.name = "%s%s" % [Avatar.SLOTS[slot], "Back" if by < 0 else "Next"]
			arrows.append(b)
		rows.add_child(Ui.row([_row_name(slot), Ui.grow(Ui._track(Ui.row([arrows[0], Ui.grow(value), arrows[1]], 4)))], 8))
		refresh.append(func(): value.text = Avatar.label(look[0], slot))
	var ends := Ui.row([Ui.grow(Ui.button("Surprise me", Ui.GLASS, func(): set_look.call(Avatar.random(), Avatar.BODY), 19, 0, "dice")), Ui.grow(Ui.primary("DONE", back, "check", 21))], 10)
	var side := Ui.panel(Ui.col([Ui.scroll(rows), ends], 8))
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.custom_minimum_size.x = 460
	side.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var page := Ui.col([_header("MY CHARACTER"), side], 14)
	for c: Control in [page, page.get_child(0), page.get_child(0).get_child(1)]: c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(page)
	for f in refresh: f.call()

## The name can be changed at any time, in a room too. An empty one does not count.
func _name_field() -> LineEdit:
	var e := LineEdit.new()
	e.name = "Name"
	e.text = Settings.data.name
	e.max_length = 14
	e.custom_minimum_size.y = 50
	e.text_changed.connect(func(t: String):
		if t.strip_edges() == "": return
		Settings.data.name = t.strip_edges()
		Settings.save_all())
	e.focus_exited.connect(func(): if e.text.strip_edges() == "": e.text = Settings.data.name)
	return e

func _row_name(slot: int) -> Label:
	var l := Ui.label(Avatar.SLOTS[slot], 16, Ui.MUTED)
	l.custom_minimum_size.x = 92
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

# ---------------------------------------------------------------- how to play

func how_to() -> void:
	var r := _screen("howto", "lobby")
	var b := Defs.bal
	var pages := [
		[["Goal", "Knock out opponents. Each knockout is one point. Rounds last %d minutes, the highest score wins. A tie means %d seconds of overtime with items appearing twice as fast. Still tied? It is a draw." % [b.round_time / 60, b.overtime]],
		["Health and respawn", "You have %d health. At zero you are out for %d seconds, then return at a random safe place with %d seconds of protection. Attacking ends the protection." % [b.max_hp, b.respawn_time, b.spawn_protection]],
		["Two floors", "Use stairs and ramps to go up. Fight on the bridges, throw things and people down, but remember that they can come back up."],
		["Hazards", "A red circle or shaking machine is a warning. Boulders, hammers, falling ice and swings take %d health, lava %d. Quicksand slows you and drags you in: keep moving, because its middle swallows you. The icy water takes %d health at once, and you must swim out within %s seconds, or you freeze. Losing to a hazard gives the other team a point." % [b.hazard_big, b.hazard_medium, b.cold_water, String.num(b.swim_time, 1)]]],
		[["On a phone", "Left thumb: move. Right thumb: PUNCH (%d damage, quick), KICK (%d, slow, big push), GRAB, DODGE, JUMP and RUN (tap it on and off). The buttons change with what you are carrying." % [b.punch_damage, b.kick_damage]],
		["On a computer", "WASD to move. J punch, K kick, L to grab, L again to throw or use, O drop, Space to jump, hold Shift to run, Q to dodge."],
		["Grab and throw", "GRAB picks up items and opponents. While carrying you can only move, throw or drop. A thrown opponent takes %d to %d damage, more when they fall from upstairs. If someone lifts you, mash the buttons: you get free after %d to %s seconds. A hit from an opponent knocks the weapon out of your hands. Back on your feet, nobody can grab you for %d seconds." % [b.throw_player_damage_min, b.throw_player_damage_max, b.hold_player_min, String.num(b.hold_player_max, 1), b.regrab_immunity]],
		["Energy", "The blue bar below your health. Running empties it in %s seconds, a jump takes %d%%, a dodge %d%%. Throwing an opponent takes %d%%, and you need that much to lift one. It fills up again in %d seconds while you are not running." % [String.num(b.run_time, 1).trim_suffix(".0"), roundi(b.jump_energy * 100), roundi(b.dodge_energy * 100), roundi(b.throw_player_energy * 100), b.energy_regen_time]],
		["Playing on local Wi-Fi", "Turn on one phone's hotspot or join the same router, open Local Wi-Fi, and let one player create the room. The full guide is on that screen."]]]
	var place := MarginContainer.new()
	_expand(place)
	var show := func(at: int) -> void:
		for c in place.get_children(): c.queue_free()
		var grid := GridContainer.new()
		grid.columns = 2
		for k in ["h_separation", "v_separation"]: grid.add_theme_constant_override(k, 12)
		if at < 2:
			for s in pages[at]: grid.add_child(_info_card(s[0], s[1], Ui.GOLD))
		else:
			for i in range(1, 26):
				var d := Defs.item(i)
				var note := "%d damage" % d.damage if d.damage else "No damage" if d.kind in [ItemDef.Kind.TRAP, ItemDef.Kind.IMPACT] else "Helps you"
				grid.add_child(_info_card(d.title, "%s. %s. %s." % [["Common", "Rare", "Legendary"][d.rarity], note, d.hint], [Color(0.8, 0.82, 0.92), Color(0.4, 0.75, 1), Ui.GOLD][d.rarity], 15))
		place.add_child(Ui.scroll(grid))
	show.call(0)
	var tabs := Ui.choice(["Rules", "Controls", "Items"], 0, show)
	tabs.custom_minimum_size.x = 460
	r.add_child(Ui.col([_header("HOW TO PLAY", tabs), place], 16))

func _info_card(title: String, text: String, c: Color, fs := 17) -> Control:
	var bar := ColorRect.new()
	bar.color = c
	bar.custom_minimum_size.x = 4
	return Ui.grow(Ui.panel(Ui.row([bar, Ui.grow(Ui.col([Ui.label(title, 21 if fs > 15 else 19), Ui.label(text, fs, Ui.MUTED, false, true)], 3))], 14)))

# ---------------------------------------------------------------- settings

func settings() -> void:
	var r := _screen("settings", "lobby")
	var s := Settings.data
	var save := func(): Settings.save_all(); Settings.apply(get_viewport())
	var field := func(k: String, limit: int) -> LineEdit:
		var e := LineEdit.new()
		e.text = str(s[k])
		e.max_length = limit
		e.custom_minimum_size.y = 50
		e.text_changed.connect(func(t):
			if k == "port": s.port = clampi(int(t), 1, 65535)
			else: s[k] = t.strip_edges()
			save.call())
		return e
	var slider := func(k: String) -> HSlider:
		var h := HSlider.new()
		h.max_value = 1.0
		h.step = 0.05
		h.value = s[k]
		h.custom_minimum_size = Vector2(200, 40)
		h.value_changed.connect(func(v): s[k] = v; save.call(); if k == "sfx": Sfx.personal("select"))
		return h
	var left := Ui.col([Ui.field("Your name", _name_field()), Ui.field("Sound effects", slider.call("sfx")), Ui.field("Music", slider.call("music"))], 16)
	if not Net.web: left.add_child(Ui.field("Online server address and port", Ui.row([Ui.grow(field.call("server", 64), 3), Ui.grow(field.call("port", 5))])))
	var right := Ui.col([Ui.field("Graphics", Ui.choice(["Low", "Medium", "High"], s.quality, func(i): s.quality = i; save.call())),
		Ui.field("Frames per second (30 keeps a phone cool)", Ui.choice(["30", "60"], 0 if s.fps == 30 else 1, func(i): s.fps = [30, 60][i]; save.call())),
		Ui.field("Camera shake", Ui.choice(["Off", "On"], int(s.shake), func(i): s.shake = i == 1; save.call())),
		Ui.field("Buttons on the screen", Ui.button("Place, size, opacity", Ui.GLASS, controls, 18, 0, "sliders"))], 16)
	r.add_child(Ui.col([_header("SETTINGS"), Ui.row([Ui.grow(Ui.panel(left)), Ui.grow(Ui.panel(right))], 16)], 16))

## Where the player arranges the buttons, over the settings or over a match.
func controls() -> void:
	if root.has_node("ask"): root.get_node("ask").hide(); root.get_node("ask").queue_free()
	var hidden: Array = root.get_children().filter(func(c): return c.visible)
	if game: hidden.append(game.pad)
	for c in hidden: c.visible = false
	var e := PadEditor.new()
	e.name = "controls"
	e.closed.connect(func(): for c in hidden: if is_instance_valid(c): c.visible = true)
	root.add_child(e)

# ---------------------------------------------------------------- match and results

## The loading picture comes first, because on a browser or as the host this device also prepares the match of the server.
func _start_match() -> void:
	if loading: return
	# The server will say no, and why.
	if Net.room.members.any(func(m): return m.peer != Net.room.host and not m.ready): Net.request(Net.C2S.START); return
	_show_loading(Net.room.cfg)
	var mine := loading
	await _drawn(3 if not Loading.on_page() else 8)      # the page needs a moment to put its picture up
	if loading != mine: return
	Net.request(Net.C2S.START)
	await get_tree().create_timer(10.0).timeout
	if loading == mine and not game: _stop_loading(); say("The server does not answer")

func _show_loading(c: Dictionary) -> void:
	if not loading:
		loading = Loading.new()
		add_child(loading)
	loading.arena(c.arena, "  •  ".join([("Royal Rumble" if c.ffa else "%d v %d" % [c.size_a, c.size_b]), "One round" if c.best_of == 1 else "Best of %d" % c.best_of]))

func _stop_loading() -> void:
	if loading: loading.leave()
	loading = null

func _drawn(frames: int) -> void:
	for i in frames: await get_tree().process_frame

func _on_match(d: Dictionary) -> void:
	_show_loading(Net.room.cfg)
	if game:
		game.queue_free()
		game = null
	var r := _screen("game", "")
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game = GameView.new()
	add_child(game)
	game.begin(d)
	game.visible = false
	_prepare(game, d)
	game.finished.connect(func(res):
		last_result = res
		results())
	var b := Ui.square("pause", _ask_leave, "click", Color(0.075, 0.06, 0.155, 0.62))
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	r.add_child(b)

## Does the work before a match between the frames, so that the loading picture keeps moving.
func _prepare(g: GameView, d: Dictionary) -> void:
	# The match can end or start again in any of these frames. Then this one is none of our business any more.
	var over := func() -> bool: return not is_instance_valid(g) or game != g
	await _drawn(2)
	if over.call(): return
	var steps := g.load_steps(d)
	var slice := 150 if Loading.on_page() else 12      # milliseconds between two frames; the page moves by itself
	var until := Time.get_ticks_msec() + slice
	for i in steps.size():
		steps[i].call()
		loading.progress = 0.75 * (i + 1) / steps.size()
		if Time.get_ticks_msec() < until: continue
		await _drawn(1)
		if over.call(): return
		until = Time.get_ticks_msec() + slice
	g.visible = true
	steps = g.draw_steps()
	for i in steps.size():
		steps[i].call()
		loading.progress = 0.75 + 0.25 * (i + 1) / steps.size()
		await _drawn(1)
		if over.call(): return
	while loading.age < Loading.LEAST or loading.shown < 0.99:
		await _drawn(1)
		if over.call(): return
	g.go()
	Net.request(Net.C2S.LOADED)
	var asked := Time.get_ticks_msec()
	while g.snaps.is_empty():
		await _drawn(1)
		if over.call(): return
		loading.waiting = Time.get_ticks_msec() - asked > 600
	await _drawn(2)
	if not over.call(): _stop_loading()

func _ask_leave() -> void:
	if root.has_node("ask"): root.get_node("ask").queue_free(); return
	var words := Ui.label("The match keeps running." if not Net.server else "You are the host. The match ends for everyone.", 18, Ui.MUTED, true)
	_ask(Ui.col([Ui.title("LEAVE THIS MATCH?", 28, Color.WHITE, true), words, _gap(0, 6),
		Ui.row([Ui.grow(Ui.button("Leave", Color(Ui.RED, 0.95), func(): _leave_room(), 20, 170, "exit", "back")), Ui.grow(Ui.primary("KEEP PLAYING", func(): root.get_node("ask").queue_free(), "play", 21, 240))], 12),
		Ui.button("Place, size and opacity of the buttons", Ui.GLASS, controls, 18, 0, "sliders")]))

func results() -> void:
	var res := last_result
	var r := _screen("results", "results")
	var title := "IT'S A DRAW!"
	if res.winner >= 0: title = "%s WINS!" % (res.info[res.winner].name if res.ffa else ["RED TEAM", "BLUE TEAM"][res.winner])
	var i_won: bool = res.winner >= 0 and res.info[res.me].team == res.winner
	Sfx.music("")
	Sfx.personal("win" if i_won else "lose", 0.0, 0.0)
	# Both teams by name, the winners first.
	var sub := Ui.row([], 14)
	sub.alignment = BoxContainer.ALIGNMENT_CENTER
	if not res.ffa:
		for t in [1, 0] if res.winner == 1 else [0, 1]:
			var role := "" if res.winner < 0 else "Winners:  " if t == res.winner else "Losers:  "
			var won := "  %d %s" % [res.wins[t], "round" if res.wins[t] == 1 else "rounds"] if res.best_of > 1 else ""
			sub.add_child(Ui.chip("%s%s  %d KO%s" % [role, ["RED TEAM", "BLUE TEAM"][t], res.scores[t], won], "crown" if t == res.winner else "", Color(Defs.TEAM_COLORS[t].darkened(0.25), 0.92)))
	var order: Array = range(res.info.size())
	order.sort_custom(func(a, b): return res.info[a].kos > res.info[b].kos or (res.info[a].kos == res.info[b].kos and res.info[a].deaths < res.info[b].deaths))
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("h_separation", 28)
	table.add_theme_constant_override("v_separation", 3)
	for i in order:
		var p: Dictionary = res.info[i]
		var c: Color = Ui.GOLD if i == res.me else Color.WHITE if res.ffa else Defs.TEAM_COLORS[p.team].lightened(0.5)
		var kos := Ui.label("%d KO" % p.kos, 15, c)
		var downs := Ui.label("%d down%s" % [p.deaths, ", %d rounds" % res.wins[p.team] if res.ffa and res.best_of > 1 else ""], 15, Ui.MUTED)
		kos.custom_minimum_size.x = 52
		downs.custom_minimum_size.x = 66
		table.add_child(Ui.grow(Ui.row([Ui.grow(Ui.label(p.name, 15, c)), kos, downs], 8)))
	var pane := Ui.panel(Ui.scroll(table))
	pane.custom_minimum_size = Vector2(580, 170)
	var bar := Ui.col([])
	bar.name = "bar"
	bar.custom_minimum_size.x = 300
	r.add_child(Ui.col([Ui.title(title, 52, Ui.GOLD, true), sub, _spacer(), Ui.row([pane, Ui.grow(_gap(0)), bar])], 4))
	_fill_results_buttons()

func _fill_results_buttons() -> void:
	var bar: Node = root.find_child("bar", true, false)
	if not bar or Net.room.is_empty(): return
	for c in bar.get_children(): c.queue_free()
	var room := Net.room
	var mine := {}
	var waiting := 0
	for m in room.members:
		if m.peer == room.me: mine = m
		elif m.peer != room.host and not m.ready: waiting += 1
	if room.host == room.me: bar.add_child(Ui.primary("REMATCH" if waiting == 0 else "REMATCH (%d not ready)" % waiting, _start_match, "again", 23 if waiting == 0 else 18))
	elif mine.get("ready", false): bar.add_child(Ui.button("Waiting for the host", Ui.PANEL, func(): pass, 19))
	else: bar.add_child(Ui.primary("REMATCH", func(): Net.request(Net.C2S.SET, {"ready": true}), "again", 23))
	bar.add_child(Ui.button("Return to lobby", Ui.PANEL, lobby, 19, 0, "people"))
	bar.add_child(Ui.button("Leave", Ui.PANEL, _leave_room, 19, 0, "exit", "back"))

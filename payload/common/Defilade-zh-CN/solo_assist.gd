extends CanvasLayer

const GAME_SCRIPT := "res://scripts/core/game.gd"
const FACTION_SCRIPT := "res://scripts/core/faction.gd"
const SQUAD_CARDS_SCRIPT := "res://scripts/logistics/squad_cards.gd"
const DEMO_FRONT_SCRIPT := "res://scripts/core/demo_front.gd"
const MAP_GEN_SCRIPT := "res://scripts/world/map_gen.gd"
const MAP_PICTURE_SCRIPT := "res://scripts/ui/map_picture.gd"
const GEN_ROUTE := &"defilade_assist_map_route"
const GEN_SELECTOR := &"defilade_assist_map_selector"
const VEHICLE_SCRIPT := "res://scripts/vehicles/vehicle.gd"
const SCUD_KIND := 26
const SCUD_HULL := "res://Assets/Vehicles/Scud/scud.scn"
const SCUD_MISSILE := "res://Assets/Vehicles/Scud/scud_missile.scn"
const FACTION_NAMES := ["蓝方 · 西方", "红方 · 东方", "叛军"]
const RTS_MODE := 4
const CONQUEST_RULES := 1
const SUPPLY_BONUS := 500.0
const MANPOWER_BONUS := 50.0
const SUPPLY_FLOOR := 1200.0
const MANPOWER_FLOOR := 40.0
const INFANTRY_HEALTH := 100.0
const PANEL_MIN := Vector2(344.0, 272.0)
const PANEL_START := Vector2(476.0, 560.0)
const PANEL_MARGIN := 12.0
const ENTRY_DRAG_THRESHOLD := 6.0
const ENTRY_SETTINGS := "user://defilade_assist_entry.cfg"
const TEXT_MUTED := Color("#aab7c6")
const TEXT_ACCENT := Color("#e7c68e")
const MAX_SQUAD_SIZE := 8
const TROOPS := [
	["步枪兵", 0], ["机枪手", 1], ["精确射手", 2], ["医护兵", 3],
	["RPG 射手", 5], ["工兵", 10], ["狙击手", 16],
	["支援兵", 4], ["无人机操作员", 6],
]
# Vehicle.Kind and the squad card IDs used by Defilade Demo v0.1.205.
const DEPLOYMENTS := [
	["步枪班", -1, 67], ["机枪支援班", -1, 68], ["反装甲班", -1, 69],
	["工兵班", -1, 71], ["迫击炮班", -1, 73], ["狙击组", -1, 74],
	["反坦克导弹班", -1, 76], ["支援班", -1, 77],
	["T-90 主战坦克", 12, -1], ["豹 2 主战坦克", 7, -1],
	["BMP 步兵战车", 8, -1], ["布雷德利步兵战车", 9, -1],
	["弹药补给车", 10, -1],
	["T-90 + 步枪班", 12, 67], ["豹 2 + 机枪支援班", 7, 68],
	["BMP + 工兵班", 8, 71], ["布雷德利 + 步枪班", 9, 67],
	["弹药补给车 + 支援班", 10, 77],
	["侦察班", -1, 70], ["便携防空班", -1, 72], ["特战班", -1, 83],
	["装甲运兵车", 1, -1], ["运输卡车", 2, -1], ["火炮车", 5, -1],
	["自行防空车", 13, -1], ["架桥车", 14, -1], ["斯特赖克运兵车", 19, -1],
	["MaxxPro 防地雷车", 22, -1], ["工程挖掘机", 24, -1],
	["冰雹火箭炮", 3, -1], ["MT-LB 装甲输送车", 17, -1], ["TOS 火箭炮", 18, -1],
	["BTR 装甲运兵车", 20, -1], ["Kozak 装甲车", 21, -1],
	["武装皮卡", 4, -1], ["军用吉普", 23, -1], ["无人地面载具", 25, -1],
	["T-72 主战坦克", 27, -1], ["喀秋莎火箭炮", 28, -1],
	["飞毛腿（SCUD）发射车", SCUD_KIND, -1],
]
# 直升机（雌鹿 6 / 阿帕奇 15 / 黑鹰 16）不在这个表里：它们由 game 的 Helipads
# 系统按停机坪分配，走 spawn_rts_vehicle 的地面载具通道会破坏停机坪记账。

enum GeometryDrag { NONE, MOVE, RESIZE }

var _panel: PanelContainer
var _open_button: Button
var _home_entry := false
var _entry_settings := ConfigFile.new()
var _entry_grab_at := Vector2.INF
var _entry_grab_offset := Vector2.ZERO
var _entry_moved := false
var _pause_button: Button
var _speed_slider: HSlider
var _speed_readout: Label
var _reveal_fog_button: Button
var _balance_line: Label
var _status: Label
var _give_button: Button
var _reserve_button: Button
var _heal_button: Button
var _auto_supply: CheckButton
var _troop_type: OptionButton
var _troop_count: SpinBox
var _deploy_type: OptionButton
var _deploy_target: OptionButton
var _equipment_side: OptionButton
var _troop_button: Button
var _deploy_button: Button
var _deploy_hint: Label
var _field_count: Label
var _factions: GDScript
var _squad_cards: GDScript
var _deploy_list_side := -2
var _deploy_list_team := -2
var _deploy_target_match := -1
var _deployment_tactics: VBoxContainer
var _tabs: TabContainer
var _battle_index := -1
var _deployment_index := -1
var _skirmish_index := -1
var _lan_index := -1
var _lan: Node
var _map_options: OptionButton
var _match_mode: OptionButton
var _matchup_options: OptionButton
var _skirmish_button: Button
var _start_without_fog: CheckButton
var _map_size_options: OptionButton
var _map_size_note: Label
var _drones_toggle: CheckButton
var _ai_options: OptionButton
var _tickets_choice: OptionButton
var _tickets_custom: SpinBox
var _gen_tickets_choice: OptionButton
var _gen_tickets_custom: SpinBox
const TICKET_CHOICES := [
	["默认（经典 150 票）", 0], ["200 票", 200], ["250 票", 250], ["400 票", 400],
	["500 票", 500], ["600 票", 600], ["800 票", 800], ["自定义…", -1],
]
const AI_GENERALS := [
	["默认", "default"], ["实验版", "experimental"],
	["实验版 v2", "experimental_v2"], ["实验版 · 玩家 1", "experimental_player1"],
]
const GENERATOR_MAP_ID := 11
const GEN_BIOMES := [["冬天", "W"], ["秋天", "A"]]
const GEN_STARTS := [["对向", "F"], ["交叉", "X"], ["任意", "R"]]
const GEN_SIDES := [["蓝方 · 西方", 0], ["红方 · 东方", 1]]
const SIDE_NAMES := ["蓝方", "红方", "叛军"]
const ASSAULT_PLAYS := [
	["自动", "auto"], ["默认突击", "default"], ["班组突击", "assault"], ["钳形夹击", "pincer"],
	["正面突击", "line"], ["烟幕突击", "smoke"], ["战壕突击", "trench"], ["房屋突入", "breach"],
	["地堡突入", "bunker"], ["渗透", "creep"], ["交替跃进", "rush"], ["火力支援", "support"],
	["左翼包抄", "flank_l"], ["右翼包抄", "flank_r"],
]
var _assault_default_index := 0
var _assault_options: Array[OptionButton] = []
var _map_generator: GDScript
var _gen_biome: OptionButton
var _gen_size: OptionButton
var _gen_cities: SpinBox
var _gen_industry: SpinBox
var _gen_towns: SpinBox
var _gen_rivers: SpinBox
var _gen_hills: SpinBox
var _gen_woods: SpinBox
var _gen_starts: OptionButton
var _gen_seed: LineEdit
var _gen_preview: Label
var _gen_button: Button
var _gen_preview_button: Button
var _gen_preview_rect: TextureRect
var _gen_preview_note: Label
var _gen_limit_note: Label
var _gen_confirm: ConfirmationDialog
var _gen_random_seed := ""
var _gen_busy := false
var _gen_result_key := ""
var _gen_result: Dictionary = {}
var _gen_match_selection: Dictionary = {}
var _gen_player: OptionButton
var _gen_enemy: OptionButton
var _gen_spectate: CheckButton
var _gen_infantry: CheckButton
var _gen_drones: CheckButton
var _gen_ai: OptionButton
var _gen_nofog: CheckButton
var _generator_index := -1
var _click_deploy: CheckButton
var _awaiting_point := false
var _pending_personnel := false
var _skirmish_maps: Array = []
var _starting_skirmish := false
var _drag: GeometryDrag = GeometryDrag.NONE
var _drag_mouse := Vector2.ZERO
var _drag_rect := Rect2()
var _match_id := 0
var _next_refresh_msec := 0
var _paused_by_assist := false
var _speed_changed := false
var _speed_before_assist := 1.0
var _skirmish_prep: SpinBox
var _generator_prep: SpinBox
var _prep_clock: Label
var _prep_game: Game
var _prep_previous_config := 0
var _prep_live := false
var _prep_remaining := 0.0
var _prep_last_msec := 0
var _prep_modes: Dictionary = {}
var _prep_brains: Dictionary = {}


func _ready() -> void:
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	var catalog_file := OS.get_executable_path().get_base_dir().path_join("Defilade-zh-CN/skirmish_catalog.json")
	if FileAccess.file_exists(catalog_file):
		var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_file))
		if catalog is Array:
			_skirmish_maps = catalog
	_entry_settings.load(ENTRY_SETTINGS)
	_build_panel()
	_prep_clock = Label.new()
	_prep_clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prep_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prep_clock.add_theme_font_size_override("font_size", 19)
	_prep_clock.add_theme_constant_override("outline_size", 6)
	add_child(_prep_clock)
	_prep_clock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_prep_clock.offset_left = -144
	_prep_clock.offset_right = 144
	_prep_clock.offset_top = 16
	_prep_clock.hide()
	process_physics_priority = -10
	set_physics_process(false)
	_panel.hide()
	_open_button.hide()
	get_viewport().size_changed.connect(_fit_panel_to_viewport)
	get_viewport().size_changed.connect(_fit_entry_to_viewport)
	print("[Defilade Assist] Ready. F8 opens the panel; F7 toggles battle pause.")


func _exit_tree() -> void:
	_end_preparation()
	if not _gen_match_selection.is_empty():
		Engine.remove_meta(GEN_SELECTOR)
	_release_pause()
	_restore_match_speed()


func _input(event: InputEvent) -> void:
	if _entry_grab_at.is_finite() and _handle_entry_drag(event):
		return
	if _drag != GeometryDrag.NONE:
		if event is InputEventMouseMotion:
			_update_geometry_drag(get_viewport().get_mouse_position())
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_drag = GeometryDrag.NONE
			get_viewport().set_input_as_handled()
			return

	var key := event as InputEventKey
	if _awaiting_point:
		if _match_config_id(_local_match()) != _match_id:
			_awaiting_point = false
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var at := get_viewport().get_mouse_position()
			if _panel != null and _panel.visible and _panel.get_global_rect().has_point(at):
				return
			get_viewport().set_input_as_handled()
			var point := _pick_deployment_point(at)
			if not point.is_finite():
				_status.text = "没有点到地面，请在地面上再点一次。"
				return
			_awaiting_point = false
			if _pending_personnel:
				_add_personnel(point)
			else:
				_deploy_selection(point)
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			get_viewport().set_input_as_handled()
			_awaiting_point = false
			_status.text = "已取消点选。"
			return
	if key == null or not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_F8 or key.keycode == KEY_F8:
		get_viewport().set_input_as_handled()
		_toggle_panel()
	elif key.physical_keycode == KEY_F7 or key.keycode == KEY_F7:
		if _local_match() != null:
			get_viewport().set_input_as_handled()
			_toggle_pause()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _speed_changed and _match_config_id(_local_match()) != _match_id:
		_refresh()
	elif now >= _next_refresh_msec:
		_next_refresh_msec = now + 250
		_refresh()


func _arm_preparation(game: Game, seconds: SpinBox, spectate: bool) -> void:
	_end_preparation()
	if spectate or not seconds.get_parent().visible:
		return
	seconds.apply()
	_prep_game = game
	_prep_previous_config = game.cfg.get_instance_id()
	_prep_remaining = clampf(seconds.value, 1.0, 300.0)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var game := _prep_game
	if not is_instance_valid(game) or _local_game() != game or is_instance_valid(game.tester_menu):
		_end_preparation()
		return
	if game.cfg == null or game.cfg.get_instance_id() == _prep_previous_config:
		return
	if game.match_over or game.cfg.spectator or game.cfg.backdrop or game.cfg.mode != MatchConfig.Mode.RTS:
		_end_preparation()
		return
	_hold_enemy_ai(game)
	var now := Time.get_ticks_msec()
	var elapsed := (now - _prep_last_msec) * 0.001
	_prep_last_msec = now
	if LoadSlices.active or not is_instance_valid(game.pause_menu) or get_tree().paused:
		return
	if not _prep_live:
		_prep_live = true
		_prep_clock.show()
	else:
		_prep_remaining -= elapsed
		if _prep_remaining <= 0.0:
			_end_preparation()
			return
	var seconds := ceili(_prep_remaining)
	var caption := "准备时间  %02d:%02d" % [int(seconds / 60.0), seconds % 60]
	if _prep_clock.text != caption:
		_prep_clock.text = caption


func _hold_enemy_ai(game: Game) -> void:
	_hold_preparation_node(game.rts_commander)
	for squad: Squad in game.squads:
		if is_instance_valid(squad) and squad.team != game.player_team:
			_hold_preparation_node(squad)
	for vehicle: Vehicle in game.vehicles:
		if is_instance_valid(vehicle) and not vehicle.dead and vehicle.team != game.player_team:
			_hold_preparation_node(vehicle)
	for soldier: Soldier in game.soldiers:
		if not is_instance_valid(soldier) or soldier.dead or soldier.team == game.player_team:
			continue
		var brain := soldier.brain
		if is_instance_valid(brain) and not _prep_brains.has(brain):
			_prep_brains[brain] = brain.suspended
			brain.suspended = true
		_hold_preparation_node(soldier.mortar_team)
		_hold_preparation_node(soldier.drone_op)


func _hold_preparation_node(node: Node) -> void:
	if is_instance_valid(node) and not _prep_modes.has(node):
		_prep_modes[node] = node.process_mode
		node.process_mode = Node.PROCESS_MODE_DISABLED


func _end_preparation() -> void:
	set_physics_process(false)
	for brain in _prep_brains:
		if is_instance_valid(brain):
			brain.suspended = _prep_brains[brain]
	for node in _prep_modes:
		if is_instance_valid(node):
			node.process_mode = _prep_modes[node]
	_prep_brains.clear()
	_prep_modes.clear()
	_prep_game = null
	_prep_live = false
	_prep_remaining = 0.0
	_prep_last_msec = 0
	if is_instance_valid(_prep_clock):
		_prep_clock.hide()


func _toggle_panel() -> void:
	_entry_grab_at = Vector2.INF
	_drag = GeometryDrag.NONE
	_panel.visible = not _panel.visible
	if _panel.visible:
		_fit_panel_to_viewport()
	_refresh()


func _hide_for_lan_match() -> void:
	_panel.hide()
	_entry_grab_at = Vector2.INF
	_drag = GeometryDrag.NONE


func _begin_geometry_drag(event: InputEvent, handle: Control, mode: GeometryDrag) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_drag = mode
		_drag_mouse = get_viewport().get_mouse_position()
		_drag_rect = Rect2(_panel.position, _panel.size)
		handle.accept_event()


func _update_geometry_drag(mouse_at: Vector2) -> void:
	var change := mouse_at - _drag_mouse
	if _drag == GeometryDrag.RESIZE:
		_panel.size = (_drag_rect.size + change).max(PANEL_MIN)
	else:
		_panel.position = _drag_rect.position + change
	_fit_panel_to_viewport()


func _fit_panel_to_viewport() -> void:
	var screen := get_viewport().get_visible_rect().size
	var padding := Vector2.ONE * PANEL_MARGIN
	var largest := (screen - padding * 2.0).max(PANEL_MIN)
	_panel.size = _panel.size.clamp(PANEL_MIN, largest)
	var corner := (screen - padding - _panel.size).max(padding)
	_panel.position = _panel.position.clamp(padding, corner)


func _toggle_pause() -> void:
	_refresh()
	if _pause_button.disabled:
		return
	if _paused_by_assist:
		_release_pause()
	else:
		get_tree().paused = true
		_paused_by_assist = true
	_refresh()


func _release_pause() -> void:
	if _paused_by_assist:
		_paused_by_assist = false
		get_tree().paused = false


func _set_match_speed(speed: float) -> void:
	_refresh()
	if not _speed_slider.editable:
		return
	if not _speed_changed:
		_speed_before_assist = Engine.time_scale
		_speed_changed = true
	_speed_readout.text = str(speed) + "×"
	Engine.time_scale = speed


func _restore_match_speed() -> void:
	if _speed_changed:
		Engine.time_scale = _speed_before_assist
		_speed_changed = false


func _reveal_fog() -> void:
	var game := _local_match()
	if game == null:
		return
	var cfg := game.get("cfg") as Object
	if cfg.get("mode") != RTS_MODE or cfg.get("spectator") == true or cfg.get("rts_fog") != true:
		return
	var fog := game.get("fog") as Node
	var shroud := game.get("shroud") as Node
	if is_instance_valid(fog):
		fog.set_process(false)
		fog.call("reveal_all")
		game.set("fog", null)
		fog.queue_free()
	if is_instance_valid(shroud):
		shroud.call("reveal_all")
		# Apply the native fade immediately, even while the scene tree is paused.
		shroud.call("_process", 2.0)
	cfg.set("rts_fog", false)
	cfg.set("black_fog", false)
	_refresh()
	_status.text = "全图已揭开。"


func _refresh_fog_control(game: Node) -> void:
	_reveal_fog_button.disabled = true
	_reveal_fog_button.text = "揭开战争迷雾"
	if game == null:
		return
	var cfg := game.get("cfg") as Object
	if cfg.get("mode") != RTS_MODE:
		return
	if cfg.get("spectator") == true:
		_reveal_fog_button.text = "观战视角 · 全图可见"
	elif cfg.get("rts_fog") != true:
		_reveal_fog_button.text = "本局已揭开迷雾"
	else:
		_reveal_fog_button.disabled = false


func _local_game() -> Node:
	var game := get_tree().current_scene
	if not is_instance_valid(game):
		return null
	var script := game.get_script() as Script
	if script == null or script.resource_path != GAME_SCRIPT:
		return null
	if not (game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		return null
	if _lan != null and _lan.call("is_network_game"):
		return null

	var net := game.get_node_or_null("NetGame")
	if net == null or net.get("_in_net_match") != false:
		return null
	if game.get("_replay_cfg") != null or game.has_node("ReplayPlay") or net.has_node("ReplayPlay"):
		return null
	return game


func _has_custom_menu() -> bool:
	if _skirmish_maps.is_empty() or _starting_skirmish:
		return false
	var game := _local_game()
	return game != null and is_instance_valid(game.get("tester_menu"))


func _local_match() -> Node:
	var game := _local_game()
	if game == null or game.get("tester_menu") != null or game.get("match_over") != false:
		return null

	var cfg := game.get("cfg") as Object
	if cfg == null or cfg.get("backdrop") != false:
		return null
	if cfg.get("auto_battle") != false:
		return null
	var soldiers: Array = game.get("soldiers")
	var vehicles: Array = game.get("vehicles")
	if soldiers.is_empty() and vehicles.is_empty() and not game.has_node("Supply"):
		return null
	return game


func _local_battle() -> Node:
	var game := _local_match()
	if game == null:
		return null
	var cfg := game.get("cfg") as Object
	if cfg.get("spectator") != false:
		return null
	var team: int = game.get("player_team")
	var force: int = game.get("player_force")
	if team < 0 or force < 0 or not game.call("human_team", team):
		return null
	return game


func _wallet(game: Node) -> Node:
	var supply := _deployment_supply(game)
	if supply == null:
		return null
	var accounts: Array = supply.get("supply")
	var team: int = game.get("player_team")
	if team < 0 or team >= accounts.size():
		return null
	return supply


func _deployment_supply(game: Node) -> Node:
	if game == null:
		return null
	var cfg := game.get("cfg") as Object
	if cfg.get("mode") != RTS_MODE:
		return null

	var supply := game.get_node_or_null("Supply")
	if supply == null or not supply.has_method("credit") or not supply.has_method("men"):
		return null
	return supply


func _balances(game: Node, supply: Node) -> Vector2:
	var team: int = game.get("player_team")
	var force: int = game.get("player_force")
	var men := -1.0
	if supply.call("manpower_enabled"):
		men = float(supply.call("men", team, force))
	return Vector2(float(supply.call("balance", team, force)), men)


func _credit(game: Node, supply: Node, goods: float, men: float) -> void:
	var team: int = game.get("player_team")
	var force: int = game.get("player_force")
	if goods > 0.0:
		supply.call("credit", team, goods, force)
	if men > 0.0:
		supply.call("credit_men", team, men, force)


func _match_config_id(game: Node) -> int:
	if game == null:
		return 0
	var cfg := game.get("cfg") as Object
	return cfg.get_instance_id()


func _assault_play_key() -> String:
	return str(ASSAULT_PLAYS[_assault_default_index][1])


func _default_infantry_assault(game: Node) -> void:
	if game == null:
		return
	var cfg := game.get("cfg") as Object
	var command := game.get("command") as Node
	if cfg.get("tutorial") == true or not is_instance_valid(command):
		return
	var key := _assault_play_key()
	var team: int = game.get("player_team")
	for squad: Node in game.get("squads"):
		if not is_instance_valid(squad) or squad.get("team") != team:
			continue
		var assault := squad.get("assault") as Object
		if assault != null and assault.get("picked") == true:
			continue
		var members: Array = squad.get("members")
		if not members.is_empty() and command.call("_mine", squad):
			# The native setter marks the pick, so later HUD picks stay in effect.
			squad.call("set_play_named", key)


func _refresh() -> void:
	if _lan != null:
		_lan.call("refresh")
	var custom_menu := _has_custom_menu()
	var lan_available: bool = _lan != null and _lan.call("available")
	var at_home: bool = custom_menu or (_lan != null and _lan.call("at_main_menu"))
	if custom_menu and not _gen_match_selection.is_empty():
		Engine.remove_meta(GEN_SELECTOR)
		_gen_match_selection.clear()
	var match_game := _local_match()
	var game := _local_battle()
	var deployment_supply := _deployment_supply(match_game)
	var preferred_tab := _skirmish_index if custom_menu else (_lan_index if lan_available else _battle_index)
	var current_tab := _tabs.current_tab
	_set_tab_available(_battle_index, match_game != null)
	_set_tab_available(_deployment_index, deployment_supply != null)
	_set_tab_available(_skirmish_index, custom_menu)
	_set_tab_available(_generator_index, custom_menu)
	if _lan_index >= 0:
		_set_tab_available(_lan_index, lan_available)
	if current_tab != _tabs.current_tab or current_tab < 0 or _tabs.is_tab_hidden(current_tab):
		if not _tabs.is_tab_hidden(preferred_tab):
			_tabs.current_tab = preferred_tab
	if match_game == null and not custom_menu and not lan_available and _panel.visible:
		_panel.hide()
		_drag = GeometryDrag.NONE
	var match_id := _match_config_id(match_game)

	if match_id != _match_id:
		_release_pause()
		_restore_match_speed()
		_speed_slider.set_value_no_signal(1.0)
		_speed_readout.text = "1×"
		_match_id = match_id
		_deploy_list_side = -2
		_deploy_target_match = -1
		_awaiting_point = false
		_auto_supply.set_pressed_no_signal(false)
		_status.text = ""

	var tree_paused := get_tree().paused
	if not tree_paused:
		_paused_by_assist = false
	_open_button.visible = (match_game != null or custom_menu or lan_available) and not _panel.visible
	_position_entry(at_home)
	if at_home:
		_open_button.text = "修改器 / 局域网联机 / 混战  F8"
	elif lan_available:
		_open_button.text = "局域网联机  F8"
	else:
		_open_button.text = "已暂停 · 修改器  F8" if tree_paused else "修改器  F8"
	_pause_button.disabled = match_game == null or (tree_paused and not _paused_by_assist)
	_pause_button.text = "继续战斗  F7" if _paused_by_assist else "暂停战斗  F7"
	if tree_paused and not _paused_by_assist:
		_pause_button.text = "游戏已暂停"
	_speed_slider.editable = false
	if match_game != null:
		var cfg := match_game.get("cfg") as Object
		_speed_slider.editable = cfg.get("tutorial") != true
	_refresh_fog_control(match_game)
	_default_infantry_assault(game)
	if not _panel.visible and not _auto_supply.button_pressed:
		return

	var supply := _wallet(game)
	_give_button.disabled = supply == null
	_reserve_button.disabled = supply == null or not supply.call("manpower_enabled")
	_auto_supply.disabled = supply == null
	_heal_button.disabled = game == null
	if _deploy_type.is_visible_in_tree():
		_refresh_deployment_targets(match_game, game)
		var team := _deploy_target.get_selected_id()
		_troop_button.disabled = team < 0 or tree_paused
		_deployment_tactics.visible = game != null and team == int(game.get("player_team"))
		_field_count.text = "场上步兵  %d" % _personnel_count(match_game, team) if team >= 0 else "本局暂无可增援阵营"
		_refresh_deployment_options(match_game, team)
	if supply == null:
		_auto_supply.set_pressed_no_signal(false)
		if match_game != null and game == null:
			_balance_line.text = "电脑对战电脑 · 观战中"
		else:
			_balance_line.text = "进入单人关卡后可用" if game == null else "本关可暂停战斗和恢复单位生命"
		return

	var balances := _balances(game, supply)
	if _auto_supply.button_pressed and not get_tree().paused:
		var goods := maxf(0.0, SUPPLY_FLOOR - balances.x)
		var men := maxf(0.0, MANPOWER_FLOOR - balances.y) if balances.y >= 0.0 else 0.0
		if goods > 0.0 or men > 0.0:
			_credit(game, supply, goods, men)
			balances = _balances(game, supply)

	_balance_line.text = "补给  %d" % floori(balances.x)
	if balances.y >= 0.0:
		var team: int = game.get("player_team")
		var force: int = game.get("player_force")
		var max_men := float(supply.call("men_max", team, force))
		_balance_line.text += "   ·   兵力储备  %d/%d" % [floori(balances.y), floori(max_men)]


func _set_tab_available(index: int, available: bool) -> void:
	if _tabs.is_tab_hidden(index) == available:
		_tabs.set_tab_hidden(index, not available)


func _give_resources(goods: float, men: float) -> void:
	var game := _local_battle()
	var supply := _wallet(game)
	if supply == null:
		_refresh()
		return

	var before := _balances(game, supply)
	_credit(game, supply, goods, men if before.y >= 0.0 else 0.0)
	var after := _balances(game, supply)
	_refresh()
	if goods > 0.0:
		_status.text = "已增加 %d 补给" % roundi(after.x - before.x)
	elif after.y > before.y:
		_status.text = "已增加 %d 兵力储备" % roundi(after.y - before.y)
	else:
		_status.text = "兵力储备已达上限。可在「增援部署」直接增加场上人数。"


func _heal_units() -> void:
	var game := _local_battle()
	if game == null:
		_refresh()
		return

	var team: int = game.get("player_team")
	var force: int = game.get("player_force")
	var cfg := game.get("cfg") as Object
	var allow_team_only: bool = force == 0 and cfg.get("side_seats") == 0
	var counts := _heal_seat(game, team, force, allow_team_only)
	_status.text = "恢复 %d 名步兵、%d 辆载具" % [counts.x, counts.y]


func _heal_seat(game: Node, team: int, force: int, allow_team_only: bool = false) -> Vector2i:
	var soldiers: Array = game.get("soldiers")
	var vehicles: Array = game.get("vehicles")
	var healed := 0
	var repaired := 0

	for unit in soldiers:
		if _can_heal(unit, team, force, allow_team_only):
			if float(unit.get("hp")) < INFANTRY_HEALTH:
				unit.set("hp", INFANTRY_HEALTH)
				healed += 1

	for unit in vehicles:
		if _can_heal(unit, team, force, allow_team_only) and unit.has_method("max_hp"):
			var max_health := float(unit.call("max_hp"))
			if float(unit.get("hp")) < max_health:
				unit.set("hp", max_health)
				repaired += 1

	return Vector2i(healed, repaired)


func _is_live_unit(unit: Object, team: int) -> bool:
	if not is_instance_valid(unit) or unit.get("team") != team or unit.get("dead") == true:
		return false
	var health: Variant = unit.get("hp")
	return (health is float or health is int) and float(health) > 0.0


func _can_heal(unit: Object, team: int, force: int, allow_team_only: bool) -> bool:
	if not _is_live_unit(unit, team):
		return false
	var unit_force: Variant = unit.get("force")
	return unit_force == force or (unit_force == null and allow_team_only)


func _deployment_force(game: Node, team: int) -> int:
	if team == int(game.get("player_team")) and game.call("human_team", team):
		return int(game.get("player_force"))
	return -1


func _personnel_count(game: Node, team: int) -> int:
	var force := _deployment_force(game, team)
	var count := 0
	for unit in game.get("soldiers"):
		if _is_live_unit(unit, team) and (force < 0 or unit.get("force") == force):
			count += 1
	return count


func _deployment_anchor(game: Node, supply: Node, team: int) -> Vector3:
	var bases: Dictionary = supply.call("main_bases")
	var base: Variant = bases.get(team)
	if base is Vector3 and base.is_finite():
		return base
	if base is Node3D and is_instance_valid(base) and base.is_inside_tree():
		return base.global_position
	var truck_base := supply.call("truck_base", team) as Node3D
	if is_instance_valid(truck_base) and truck_base.is_inside_tree():
		return truck_base.global_position
	var force := _deployment_force(game, team)
	for unit in game.get("soldiers"):
		if _is_live_unit(unit, team) and (force < 0 or unit.get("force") == force) and unit is Node3D and unit.is_inside_tree():
			return unit.global_position
	return Vector3.INF


func _find_deployment_spots(game: Node, supply: Node, team: int, count: int) -> Array[Vector3]:
	return _spots_near(game, supply, _deployment_anchor(game, supply, team), count)


func _spots_near(game: Node, supply: Node, anchor: Vector3, count: int) -> Array[Vector3]:
	var spots: Array[Vector3] = []
	if not anchor.is_finite():
		return spots
	var occupied: Array = []
	occupied.append_array(game.get("soldiers"))
	occupied.append_array(game.get("vehicles"))
	for radius: float in [16.0, 26.0, 38.0, 52.0, 68.0]:
		for step in range(16):
			var angle := TAU * float(step) / 16.0
			var point := anchor + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
			point.y = float(supply.call("ground_y", point))
			if not point.is_finite() or not game.call("_medic_open_ground", point):
				continue
			if _spot_occupied(point, occupied, spots):
				continue
			spots.append(point)
			if spots.size() == count:
				return spots
	return spots


func _spot_occupied(point: Vector3, occupied: Array, planned: Array[Vector3]) -> bool:
	var flat_point := Vector2(point.x, point.z)
	for spot in planned:
		if flat_point.distance_squared_to(Vector2(spot.x, spot.z)) < 196.0:
			return true
	for unit in occupied:
		if is_instance_valid(unit) and unit is Node3D and unit.is_inside_tree():
			var location: Vector3 = unit.global_position
			if flat_point.distance_squared_to(Vector2(location.x, location.z)) < 49.0:
				return true
	return false


func _assign_new_troops(game: Node, team: int, force: int, from_index: int) -> void:
	if force < 0:
		return
	var soldiers: Array = game.get("soldiers")
	for index in range(from_index, soldiers.size()):
		var unit: Object = soldiers[index]
		if is_instance_valid(unit) and unit.get("team") == team and unit.get("force") != force:
			unit.set("force", force)


func _request_personnel() -> void:
	if _arm_deployment_point(true):
		return
	_add_personnel()


func _request_deploy() -> void:
	if _arm_deployment_point(false):
		return
	_deploy_selection()


func _arm_deployment_point(personnel: bool) -> bool:
	if not _click_deploy.button_pressed:
		return false
	if _selected_deployment_team(_local_match()) >= 0 and not get_tree().paused:
		_awaiting_point = true
		_pending_personnel = personnel
		_status.text = "在战场上点击「%s」的增援位置（右键取消）。" % _deploy_target.text
	return true


func _spots_at(point: Vector3, supply: Node, count: int) -> Array[Vector3]:
	var spots: Array[Vector3] = []
	var centre := float(count - 1) * 0.5
	for index in count:
		var spot := point + Vector3((float(index) - centre) * 8.0, 0.0, 0.0)
		spot.y = float(supply.call("ground_y", spot))
		if not spot.is_finite():
			continue
		spots.append(spot)
	return spots


func _pick_deployment_point(mouse: Vector2) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector3.INF
	var from := camera.project_ray_origin(mouse)
	var direction := camera.project_ray_normal(mouse)
	if not from.is_finite() or not direction.is_finite():
		return Vector3.INF
	var to := from + direction * 6000.0
	var space := camera.get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and hit.get("position") is Vector3:
			var hit_point: Vector3 = hit["position"]
			if hit_point.is_finite():
				return hit_point
	if absf(direction.y) < 0.0001:
		return Vector3.INF
	var travel := -from.y / direction.y
	if travel <= 0.0:
		return Vector3.INF
	var flat := from + direction * minf(travel, 4000.0)
	var supply := _deployment_supply(_local_match())
	if supply != null:
		flat.y = float(supply.call("ground_y", flat))
	return flat


func _add_personnel(point: Vector3 = Vector3.INF) -> void:
	var game := _local_match()
	var supply := _deployment_supply(game)
	var team := _selected_deployment_team(game)
	if team < 0 or supply == null or get_tree().paused:
		return
	_troop_count.apply()
	var requested := int(_troop_count.value)
	var groups := ceili(float(requested) / MAX_SQUAD_SIZE)
	var spots: Array[Vector3] = []
	if point.is_finite():
		spots = _spots_at(point, supply, groups)
	else:
		spots = _find_deployment_spots(game, supply, team, groups)
	if spots.size() < groups:
		_status.text = "增援位置不足。请减少人数，或重新点选地面。"
		return

	var kind: int = TROOPS[_troop_type.selected][1]
	var soldiers: Array = game.get("soldiers")
	var squads: Array = game.get("squads")
	var from_index := soldiers.size()
	var first_squad := squads.size()
	var remaining := requested
	for spot in spots:
		var kinds: Array = []
		kinds.resize(mini(remaining, MAX_SQUAD_SIZE))
		kinds.fill(kind)
		game.call("_spawn_squad", team, squads.size(), spot, kinds)
		remaining -= kinds.size()
	var human: bool = game.call("human_team", team)
	for index in range(first_squad, squads.size()):
		squads[index].set("player", human)
	_assign_new_troops(game, team, _deployment_force(game, team), from_index)
	_refresh()
	_status.text = "%s · 已部署 %d 名%s（请求 %d 名）" % [_deploy_target.text, soldiers.size() - from_index, TROOPS[_troop_type.selected][0], requested]


func _faction_limit(faction: int, entry: Array) -> String:
	if _factions == null:
		_factions = load(FACTION_SCRIPT) as GDScript
	if _squad_cards == null:
		_squad_cards = load(SQUAD_CARDS_SCRIPT) as GDScript
	if _factions == null or _squad_cards == null:
		return "无法读取游戏阵营名单"

	var rosters: Array = _factions.get("ROSTER")
	if faction < 0 or faction >= rosters.size():
		return "无法识别当前阵营"
	var hull: int = entry[1]
	if hull == SCUD_KIND:
		if not ResourceLoader.exists(SCUD_HULL) or not ResourceLoader.exists(SCUD_MISSILE):
			return "当前版本缺少飞毛腿资源"
	elif hull >= 0 and not rosters[faction].has(hull):
		return "该阵营没有此型号"
	var card: int = entry[2]
	if card >= 0 and not _squad_cards.call("card_for_side", card, faction):
		return "当前阵营无法部署该班组"
	return ""


func _deployment_limit(game: Node, team: int, entry: Array) -> String:
	var faction: int = game.call("faction_of", team)
	var reason := _faction_limit(faction, entry)
	if not reason.is_empty():
		return reason
	var hull: int = entry[1]
	var cfg := game.get("cfg") as Object
	if hull == SCUD_KIND:
		if not game.call("human_team", team):
			return "飞毛腿仅可由玩家部署并操作"
		return "纯步兵对局无法部署飞毛腿" if cfg.get("infantry") == true else ""
	if hull >= 0 and cfg.get("infantry") == true and not game.call("human_team", team):
		return "纯步兵对局无法向电脑部署载具"
	if hull >= 0 and int(game.call("rts_hull_kind", hull, team, 0, false)) != hull:
		return "当前关卡无法部署该型号"
	return ""


func _rebuild_deployment_list(game: Node, team: int, view_side: int) -> void:
	var prior := _deploy_type.get_selected_id()
	_deploy_type.clear()
	var first_usable := -1
	var prior_index := -1
	for id in DEPLOYMENTS.size():
		var entry: Array = DEPLOYMENTS[id]
		if not _faction_limit(view_side, entry).is_empty():
			continue
		var index := _deploy_type.item_count
		_deploy_type.add_item(entry[0], id)
		if team >= 0:
			var reason := _deployment_limit(game, team, entry)
			if not reason.is_empty():
				_deploy_type.set_item_disabled(index, true)
				_deploy_type.get_popup().set_item_tooltip(index, reason)
			elif first_usable < 0:
				first_usable = index
		if prior == id and not _deploy_type.is_item_disabled(index):
			prior_index = index
	if prior_index >= 0:
		_deploy_type.select(prior_index)
	elif first_usable >= 0:
		_deploy_type.select(first_usable)
	elif _deploy_type.item_count > 0:
		_deploy_type.select(0)


func _refresh_deployment_targets(game: Node, player: Node) -> void:
	if game == null or _deploy_target_match == _match_id:
		return
	_deploy_target_match = _match_id
	_deploy_target.clear()
	var own_team := int(player.get("player_team")) if player != null else -1
	var cfg := game.get("cfg") as Object
	for team in int(cfg.get("teams")):
		if team != own_team and game.call("human_team", team):
			continue
		var faction: int = game.call("faction_of", team)
		var faction_name: String = FACTION_NAMES[faction] if faction >= 0 and faction < FACTION_NAMES.size() else "阵营 %d" % (team + 1)
		var role := "我方" if team == own_team else ("敌方 AI" if own_team >= 0 else "电脑 %d" % (team + 1))
		_deploy_target.add_item("%s  /  %s" % [role, faction_name], team)
	var own_index := _deploy_target.get_item_index(own_team) if own_team >= 0 else -1
	if _deploy_target.item_count > 0:
		_deploy_target.select(maxi(0, own_index))
	_deploy_target.disabled = _deploy_target.item_count < 2


func _selected_deployment_team(game: Node) -> int:
	if game == null or _deploy_target_match != _match_config_id(game):
		return -1
	return _deploy_target.get_selected_id()


func _refresh_deployment_options(game: Node, team: int) -> void:
	var current_side := -1
	if team >= 0:
		current_side = int(game.call("faction_of", team))
	var chosen := _equipment_side.selected
	var view_side := chosen - 1 if chosen > 0 else maxi(0, current_side)
	if _deploy_list_side != view_side or _deploy_list_team != team:
		_deploy_list_side = view_side
		_deploy_list_team = team
		_rebuild_deployment_list(game, team, view_side)
	if team < 0:
		_deploy_button.disabled = true
		_deploy_hint.text = "本局暂无可增援阵营。"
		return
	var unavailable := _deploy_type.selected < 0 or _deploy_type.is_item_disabled(_deploy_type.selected)
	_deploy_button.disabled = _troop_button.disabled or unavailable
	if unavailable:
		_deploy_hint.text = "请选择增援归属阵营可用的项目。"
	elif get_tree().paused:
		_deploy_hint.text = "继续战斗后可部署。"
	elif int(DEPLOYMENTS[_deploy_type.get_selected_id()][1]) == SCUD_KIND:
		_deploy_hint.text = "部署后选中飞毛腿发射车，可用原生火力指令。"
	elif view_side != current_side:
		_deploy_hint.text = "正在浏览其他阵营。只能部署增援归属阵营可用的项目。"
	elif not game.call("human_team", team):
		_deploy_hint.text = "部署后由游戏 AI 接管。未点选位置时，单位会在该阵营基地附近生成。"
	else:
		_deploy_hint.text = "未点选位置时，单位会在我方基地附近生成。"


func _deploy_selection(point: Vector3 = Vector3.INF) -> void:
	var game := _local_match()
	var supply := _deployment_supply(game)
	var team := _selected_deployment_team(game)
	if team < 0 or supply == null or get_tree().paused or _deploy_type.selected < 0:
		return
	var option: Array = DEPLOYMENTS[_deploy_type.get_selected_id()]
	var limit := _deployment_limit(game, team, option)
	if not limit.is_empty():
		_status.text = limit
		return
	var vehicle_kind: int = option[1]
	var card: int = option[2]
	var places := int(vehicle_kind >= 0) + int(card >= 0)
	var spots: Array[Vector3] = []
	if point.is_finite():
		spots = _spots_at(point, supply, places)
	else:
		spots = _find_deployment_spots(game, supply, team, places)
	if spots.size() < places:
		_status.text = "增援位置不足。请重新点选地面。"
		return

	var force := _deployment_force(game, team)
	var soldiers: Array = game.get("soldiers")
	var from_index := soldiers.size()
	var vehicle: Object
	if vehicle_kind >= 0:
		if vehicle_kind == SCUD_KIND:
			vehicle = _spawn_solo_scud(game, team, spots[0])
		else:
			vehicle = game.call("spawn_rts_vehicle", team, spots[0], vehicle_kind)
		if force >= 0 and is_instance_valid(vehicle) and vehicle.get("team") == team and vehicle.get("force") != force:
			vehicle.set("force", force)
	if card >= 0:
		game.call("spawn_squad_card", team, spots[places - 1], card)
	_assign_new_troops(game, team, force, from_index)
	_refresh()
	var added := soldiers.size() - from_index
	var hulls := int(is_instance_valid(vehicle))
	if hulls == 0 and added == 0:
		_status.text = "当前关卡未生成「%s」。" % option[0]
	elif hulls > 0 and vehicle.get("kind") != vehicle_kind:
		var actual: int = vehicle.get("kind")
		var model_name := "型号 %d" % actual
		for entry: Array in DEPLOYMENTS:
			if entry[1] == actual and entry[2] < 0:
				model_name = str(entry[0])
				break
		_status.text = "游戏实际生成了%s，另有 %d 名步兵。" % [model_name, added]
	else:
		_status.text = "%s · %s · 新增 %d 辆载具、%d 名步兵" % [_deploy_target.text, option[0], hulls, added]


func _spawn_solo_scud(game: Node, team: int, point: Vector3) -> Node3D:
	var vehicle_script := load(VEHICLE_SCRIPT) as GDScript
	if vehicle_script == null or not vehicle_script.can_instantiate():
		return null
	var taken: Array[Vector3] = []
	var at: Vector3 = game.call("_free_vehicle_spot", point, taken)
	var facing: Vector3 = game.call("_inward", team)
	if not at.is_finite() or not facing.is_finite():
		return null
	var vehicle := vehicle_script.new() as Node3D
	if vehicle == null:
		return null
	# Use the native vehicle setup before registering it with the local match.
	# The regular RTS spawn function changes this kind according to faction.
	vehicle.name = "AssistScud"
	game.add_child(vehicle, true)
	vehicle.call("setup", game, SCUD_KIND, team, at, facing)
	if vehicle.get("kind") != SCUD_KIND or not is_instance_valid(vehicle.get("launcher")):
		vehicle.queue_free()
		return null
	vehicle.set("player", true)
	var vehicles: Array = game.get("vehicles")
	vehicles.append(vehicle)
	return vehicle


func _update_matchups() -> void:
	_matchup_options.clear()
	if _map_options == null or _skirmish_maps.is_empty():
		return
	if _map_options.selected < 0:
		_map_options.select(0)
	var chosen := clampi(_map_options.selected, 0, _skirmish_maps.size() - 1)
	var map: Dictionary = _skirmish_maps[chosen]
	for pair: Array in map["pairs"]:
		var ours: String = SIDE_NAMES[int(pair[0])]
		var theirs: String = SIDE_NAMES[int(pair[1])]
		_matchup_options.add_item("%s 对 %s" % [ours, theirs])
	if _matchup_options.item_count > 0:
		_matchup_options.select(0)


func _map_sizes() -> Array:
	if _map_options == null or _map_options.selected < 0 or _map_options.selected >= _skirmish_maps.size():
		return [1, 2]
	var map: Dictionary = _skirmish_maps[_map_options.selected]
	var sizes: Variant = map.get("sizes", [1, 2])
	if sizes is Array and (sizes as Array).size() > 0:
		return sizes
	return [1, 2]


func _add_tickets_row(rows: VBoxContainer, generator: bool) -> void:
	var choice := OptionButton.new()
	for entry: Array in TICKET_CHOICES:
		choice.add_item(str(entry[0]))
	choice.select(0)
	choice.tooltip_text = "票数先耗尽的一方落败。经典默认值为 150。"
	_add_form_row(rows, "点数（票数）", choice)
	var spin := SpinBox.new()
	spin.min_value = 50
	spin.max_value = 3000
	spin.step = 1
	spin.value = 150
	spin.suffix = "票"
	spin.select_all_on_focus = true
	var custom_row := _add_form_row(rows, "自定义票数", spin)
	custom_row.hide()
	choice.item_selected.connect(func(index: int) -> void:
		var value: int = int(TICKET_CHOICES[clampi(index, 0, TICKET_CHOICES.size() - 1)][1])
		custom_row.visible = value < 0)
	if generator:
		_gen_tickets_choice = choice
		_gen_tickets_custom = spin
	else:
		_tickets_choice = choice
		_tickets_custom = spin


func _ticket_value(choice: OptionButton, spin: SpinBox) -> int:
	if choice == null:
		return 0
	var index: int = clampi(choice.selected, 0, TICKET_CHOICES.size() - 1)
	var value: int = int(TICKET_CHOICES[index][1])
	if value < 0:
		if spin == null:
			return 150
		spin.apply()
		return int(round(spin.value))
	return value


func _refresh_map_size() -> void:
	if _map_size_options == null:
		return
	var sizes := _map_sizes()
	var keep: int = _map_size_options.selected
	_map_size_options.clear()
	for value: Variant in sizes:
		_map_size_options.add_item("大 · 更多地面" if int(value) >= 2 else "小 · 标准")
	_map_size_options.disabled = sizes.size() <= 1
	_map_size_options.select(clampi(keep, 0, sizes.size() - 1))
	if _map_size_note != null:
		if sizes.size() <= 1:
			_map_size_note.text = "该地图只有一种尺寸。"
		else:
			_map_size_note.text = "小 = 建立更快；大 ≈ 多四分之一地面，低配机更吃力。"


func _start_custom_skirmish() -> void:
	if not _has_custom_menu() or _map_options.selected < 0 or _matchup_options.selected < 0:
		return
	var game := _local_game()
	var menu: Object = game.get("tester_menu")
	var front := load(DEMO_FRONT_SCRIPT) as GDScript
	if front == null or not game.has_method("_on_tester_play"):
		_status.text = "无法读取游戏的遭遇战入口。"
		return
	var map: Dictionary = _skirmish_maps[_map_options.selected]
	var pair: Array = map["pairs"][_matchup_options.selected]
	var sizes := _map_sizes()
	var size_index: int = clampi(_map_size_options.selected, 0, sizes.size() - 1)
	var ai_index: int = clampi(_ai_options.selected, 0, AI_GENERALS.size() - 1)
	menu.set("faction_idx", int(pair[0]))
	menu.set("enemy_idx", int(pair[1]))
	menu.set("map_size", int(sizes[size_index]))
	var spectate := _match_mode.selected == 1
	menu.set("spectate", spectate)
	menu.set("fog_idx", 0 if _start_without_fog.button_pressed and not spectate else 1)
	menu.set("infantry", false)
	menu.set("drones_on", _drones_toggle.button_pressed)
	menu.set("ai_general", str(AI_GENERALS[ai_index][1]))
	var tickets := _ticket_value(_tickets_choice, _tickets_custom)
	menu.set("rts_rules", CONQUEST_RULES)
	menu.set("rts_tickets", tickets)
	print("[Defilade Assist] Local skirmish map=", int(map["id"]), " factions=", [int(pair[0]), int(pair[1])], " size=", int(sizes[size_index]), " drones=", _drones_toggle.button_pressed, " ai=", str(AI_GENERALS[ai_index][1]), " tickets=", tickets, " spectator=", spectate)
	_starting_skirmish = true
	_panel.hide()
	_open_button.hide()
	# This entry applies only to the native launch call. The game reads the Demo
	# gate before yielding to construct the map and run the normal battle setup.
	var demo_front: bool = front.get("on")
	_arm_preparation(game, _skirmish_prep, spectate)
	front.set("on", false)
	game.call("_on_tester_play", int(map["id"]))
	front.set("on", demo_front)
	_starting_skirmish = false
	_refresh()


func _random_seed() -> String:
	const ALPHABET := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var out := ""
	for index in 5:
		out += ALPHABET[randi() % ALPHABET.length()]
	return out


func _requested_gen_code() -> String:
	var biome: int = clampi(_gen_biome.selected, 0, GEN_BIOMES.size() - 1)
	var size_index: int = clampi(_gen_size.selected, 0, 2)
	var starts_index: int = clampi(_gen_starts.selected, 0, GEN_STARTS.size() - 1)
	var seed := ""
	for character in _gen_seed.text.to_upper():
		if (character >= "0" and character <= "9") or (character >= "A" and character <= "Z"):
			seed += character
	if seed.is_empty():
		if _gen_random_seed.is_empty():
			_gen_random_seed = _random_seed()
		seed = _gen_random_seed
	return "%s%d-%dC%dI%dT-R%dH%dW%d-%s-%s" % [
		str(GEN_BIOMES[biome][1]), size_index + 1,
		int(_gen_cities.value), int(_gen_industry.value), int(_gen_towns.value),
		int(_gen_rivers.value), int(_gen_hills.value), int(_gen_woods.value),
		str(GEN_STARTS[starts_index][1]), seed.left(6),
	]


func _gen_request(code: String) -> Dictionary:
	if _map_generator == null:
		_map_generator = load(MAP_GEN_SCRIPT) as GDScript
	if _map_generator == null:
		return {}
	var normal = _map_generator.call("from_code", code)
	if normal == null:
		return {}
	var settings = normal.call("duplicate")
	var extra := PackedStringArray()
	var can_extend := Engine.has_meta(GEN_ROUTE)
	for item: Array in [
		["cities", "城市", int(_gen_cities.value)],
		["towns", "城镇", int(_gen_towns.value)],
		["rivers", "河流", int(_gen_rivers.value)],
	]:
		var native_count := int(normal.get(item[0]))
		var count: int = item[2]
		if count <= native_count:
			continue
		extra.append("%s %d（原生本组合 %d）" % [item[1], count, native_count])
		if can_extend:
			settings.set(item[0], count)
	return {"settings": settings, "normal": normal, "extra": extra, "extended": can_extend and not extra.is_empty()}


func _refresh_gen_preview() -> void:
	if _gen_preview == null:
		return
	var key := _requested_gen_code()
	if key == _gen_result_key:
		return
	_gen_result_key = ""
	_gen_result.clear()
	var request := _gen_request(key)
	_gen_preview.text = str(request.settings.call("code")) if not request.is_empty() else ""
	_gen_preview_rect.hide()
	_gen_preview_rect.texture = null
	_gen_preview_note.hide()
	_gen_limit_note.hide()
	if request.is_empty() or request.extra.is_empty():
		return
	var message := "超出原生范围 · %s" % "、".join(request.extra)
	if request.extended:
		message += "\n地形可能放不下，加载也可能变慢。开局前会先校验并确认。"
	else:
		message += "\n当前构建只能使用原生数值，地图码显示的是实际数值。"
	_gen_limit_note.text = message
	_gen_limit_note.show()


func _gen_spin(grid: GridContainer, text: String, max_value: int, value: int) -> SpinBox:
	var label := Label.new()
	label.text = text
	grid.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = 0
	spin.max_value = max_value
	spin.step = 1
	spin.value = value
	spin.custom_minimum_size.x = 66
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.select_all_on_focus = true
	spin.value_changed.connect(func(_value: float) -> void: _refresh_gen_preview())
	grid.add_child(spin)
	return spin


func _apply_terrain_inputs() -> void:
	for spin: SpinBox in [_gen_cities, _gen_industry, _gen_towns, _gen_rivers, _gen_hills, _gen_woods]:
		if spin.get_line_edit().has_focus():
			spin.apply()


func _prepare_generated_map() -> bool:
	if _gen_busy:
		return false
	_apply_terrain_inputs()
	var key := _requested_gen_code()
	if key == _gen_result_key:
		return true
	_refresh_gen_preview()
	var request := _gen_request(key)
	if request.is_empty():
		_status.text = "无法读取地图生成器。"
		return false

	_gen_busy = true
	_gen_preview_button.disabled = true
	_gen_button.disabled = true
	_status.text = "正在生成并校验地图…"
	await get_tree().process_frame
	await get_tree().process_frame
	var rolled: Dictionary = {}
	if _has_custom_menu() and key == _requested_gen_code():
		rolled = _map_generator.call("roll", request.settings)
	_gen_busy = false
	_gen_preview_button.disabled = false
	_gen_button.disabled = false
	if not _has_custom_menu() or key != _requested_gen_code():
		_status.text = ""
		return false
	if rolled.is_empty() or rolled.get("front") == null or rolled.get("settings") == null:
		_status.text = "无法生成这张地图。"
		return false

	var resolved = rolled.settings
	_gen_result_key = key
	_gen_result = rolled
	_gen_result["code"] = str(resolved.call("code"))
	_gen_result["native_code"] = str(request.normal.call("code"))
	_gen_result["extended"] = request.extended
	_gen_result["extra"] = request.extra
	_gen_preview.text = _gen_result.code
	_status.text = ""
	return true


func _roll_generated_preview() -> void:
	if not await _prepare_generated_map():
		return
	_show_generated_preview()


func _show_generated_preview() -> void:
	var front = _gen_result.front
	var settings = _gen_result.settings
	var picture := load(MAP_PICTURE_SCRIPT) as GDScript
	if picture == null:
		_status.text = "地图已校验，但当前版本无法绘制缩略图。"
		return
	if _gen_preview_rect.texture == null:
		var preview: Image = picture.call("paint", front, settings, 384)
		if preview == null or preview.is_empty():
			_status.text = "地图已校验，但没有生成缩略图。"
			return
		_gen_preview_rect.texture = ImageTexture.create_from_image(preview)
	_gen_preview_rect.show()
	_gen_preview_note.text = "%s\n蓝色三角为我方起点，红色三角为对方起点。" % _gen_map_counts(front)
	var problems: Array = _gen_result.problems
	if not problems.is_empty():
		_gen_preview_note.text += "\n" + _gen_problem_text(problems, _gen_result.extended)
	_gen_preview_note.show()
	var scroll := _gen_preview_rect.find_parent("Content") as ScrollContainer
	if scroll != null:
		scroll.ensure_control_visible.call_deferred(_gen_preview_rect)


func _gen_map_counts(front: Object) -> String:
	var cities := 0
	var towns := 0
	var rivers := 0
	var river_net = front.get("river_net")
	if river_net != null:
		rivers = (river_net.get("courses") as Array).size()
	for index: int in front.call("towns"):
		if front.call("is_city", index):
			cities += 1
		else:
			towns += 1
	return "实际布局  ·  城市及工业区 %d  ·  城镇 %d  ·  河流 %d" % [cities, towns, rivers]


func _gen_problem_text(problems: Array, extended: bool) -> String:
	if problems.is_empty():
		return ""
	var message := "原生校验未通过"
	for issue in problems:
		var line := str(issue)
		if line.begins_with("cities and works: "):
			return "%s，城市及工业区仅生成 %s。" % [message, line.trim_prefix("cities and works: ").replace(" of ", "/")]
		if line.begins_with("towns: "):
			return "%s，城镇仅生成 %s。" % [message, line.trim_prefix("towns: ").replace(" of ", "/")]
		if line.begins_with("rivers: "):
			return "%s，河流仅生成 %s。" % [message, line.trim_prefix("rivers: ").replace(" of ", "/")]
	return message + ("，请换种子、减少密度或增大地图。" if extended else "，布局可能有缺项。")


func _start_generated_map() -> void:
	if not _has_custom_menu():
		return
	if not await _prepare_generated_map():
		return
	if _gen_result.extended:
		if not _gen_result.problems.is_empty():
			_show_generated_preview()
			_status.text = _gen_problem_text(_gen_result.problems, true) + " 本次超限开局已拦截。"
			return
		_gen_confirm.dialog_text = "当前设置超出原生生成范围\n%s\n\n已通过布局校验。较密的地图可能加载更久或降低帧率。继续开局？" % "、".join(_gen_result.extra)
		_gen_confirm.popup_centered(Vector2i(420, 0))
		return
	_launch_prepared_map()



func _launch_prepared_map() -> void:
	if not _has_custom_menu() or _gen_result.is_empty() or _gen_result_key != _requested_gen_code():
		return
	var game := _local_game()
	var menu: Object = game.get("tester_menu")
	var front := load(DEMO_FRONT_SCRIPT) as GDScript
	if front == null or not game.has_method("_on_tester_play"):
		_status.text = "无法读取游戏的遭遇战入口。"
		return
	var code: String = _gen_result.code
	var native_code: String = _gen_result.native_code
	if Engine.has_meta(GEN_ROUTE):
		_gen_match_selection = {"native_code": native_code, "code": code, "settings": _gen_result.settings}
		Engine.set_meta(GEN_SELECTOR, _select_prepared_map)
	elif _gen_result.problems.is_empty():
		native_code = code
	var ai_index: int = clampi(_gen_ai.selected, 0, AI_GENERALS.size() - 1)
	var spectate := _gen_spectate.button_pressed
	var our_side: int = int(GEN_SIDES[clampi(_gen_player.selected, 0, GEN_SIDES.size() - 1)][1])
	var their_side := 1 - our_side
	menu.set("gen_code", native_code)
	menu.set("map_idx", GENERATOR_MAP_ID)
	menu.set("faction_idx", our_side)
	menu.set("enemy_idx", their_side)
	menu.set("spectate", spectate)
	menu.set("fog_idx", 0 if _gen_nofog.button_pressed and not spectate else 1)
	menu.set("infantry", _gen_infantry.button_pressed)
	menu.set("drones_on", _gen_drones.button_pressed)
	menu.set("ai_general", str(AI_GENERALS[ai_index][1]))
	var tickets := _ticket_value(_gen_tickets_choice, _gen_tickets_custom)
	menu.set("rts_rules", CONQUEST_RULES)
	menu.set("rts_tickets", tickets)
	print("[Defilade Assist] Generated map code=", code, " sides=", our_side, "/", their_side, " infantry=", _gen_infantry.button_pressed, " drones=", _gen_drones.button_pressed, " ai=", str(AI_GENERALS[ai_index][1]), " tickets=", tickets, " spectator=", spectate)
	_starting_skirmish = true
	_panel.hide()
	_open_button.hide()
	# Same demo gate workaround as the preset-map entry: the flag is restored
	# right after the native launch call returns.
	var demo_front: bool = front.get("on")
	_arm_preparation(game, _generator_prep, spectate)
	front.set("on", false)
	game.call("_on_tester_play", GENERATOR_MAP_ID)
	front.set("on", demo_front)
	_starting_skirmish = false
	_refresh()


func _select_prepared_map(cfg: Object, source: String, exact: bool, rows: Object) -> Object:
	if cfg != null and source == "ground" and cfg.get("mode") == RTS_MODE and not cfg.get("backdrop") and not cfg.get("versus") and _local_game() != null:
		var code: String = cfg.get("mapgen")
		if code == _gen_match_selection.native_code or code == _gen_match_selection.code:
			var settings: Object = _gen_match_selection.settings.call("duplicate")
			cfg.set("mapgen", _gen_match_selection.code)
			print("[Defilade Assist] Using previewed map ", _gen_match_selection.code)
			return settings
	return rows if exact else _map_generator.call("played", rows)


func _build_panel() -> void:
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("#161d26")
	surface.border_color = Color("#657180")
	surface.set_border_width_all(1)
	surface.set_corner_radius_all(10)

	_open_button = Button.new()
	_open_button.text = "修改器  F8"
	_open_button.focus_mode = Control.FOCUS_NONE
	_open_button.tooltip_text = "点击打开修改器，按住左键可拖动按钮"
	add_child(_open_button)
	_position_entry(false, true)
	_open_button.gui_input.connect(_begin_entry_drag)
	_open_button.pressed.connect(_on_entry_pressed)

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", surface)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	_panel.custom_minimum_size = PANEL_MIN
	_panel.size = PANEL_START
	_panel.position = Vector2(get_viewport().get_visible_rect().size.x - PANEL_START.x - 24.0, 64.0)

	var margins := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + edge, 12)
	_panel.add_child(margins)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	margins.add_child(rows)

	var header := HBoxContainer.new()
	rows.add_child(header)
	var title := Label.new()
	title.text = "修改器 / 混战"
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", TEXT_ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = Control.CURSOR_MOVE
	title.tooltip_text = "按住标题栏拖动"
	title.gui_input.connect(_begin_geometry_drag.bind(title, GeometryDrag.MOVE))
	header.add_child(title)
	var close := Button.new()
	close.text = "关闭  F8"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_toggle_panel)
	header.add_child(close)
	var credit := Label.new()
	credit.text = "Mod by 沙沙沙沙糖桔，Made with GPT"
	credit.add_theme_color_override("font_color", TEXT_MUTED)
	credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(credit)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_alignment = TabBar.ALIGNMENT_CENTER
	_tabs.use_hidden_tabs_for_min_size = false
	rows.add_child(_tabs)
	_battle_index = _tabs.get_tab_count()
	_build_battle_tab(_add_scroll_tab(_tabs, "战场辅助"))
	_deployment_index = _tabs.get_tab_count()
	_deploy_button = _make_action("一键部署", _request_deploy, true)
	_build_deployment_tab(_add_scroll_tab(_tabs, "增援部署", [_deploy_button]))
	_skirmish_index = _tabs.get_tab_count()
	_skirmish_button = _make_action("开始单人遭遇战", _start_custom_skirmish, true)
	_build_skirmish_tab(_add_scroll_tab(_tabs, "自定义遭遇战", [_skirmish_button]))
	_generator_index = _tabs.get_tab_count()
	_gen_button = _make_action("用这张地图开始", _start_generated_map, true)
	_gen_preview_button = _make_action("预览地图", _roll_generated_preview)
	_build_generator_tab(_add_scroll_tab(_tabs, "自定义地图", [_gen_preview_button, _gen_button]))
	_build_lan_tab()
	_gen_confirm = ConfirmationDialog.new()
	_gen_confirm.title = "确认超限地图"
	_gen_confirm.ok_button_text = "确认开局"
	_gen_confirm.cancel_button_text = "返回修改"
	_gen_confirm.confirmed.connect(_launch_prepared_map)
	add_child(_gen_confirm)
	_tabs.set_tab_hidden(_skirmish_index, true)
	_tabs.set_tab_hidden(_generator_index, true)
	_tabs.tab_changed.connect(func(_index: int) -> void: _refresh.call_deferred())

	var footer := HBoxContainer.new()
	rows.add_child(footer)
	_status = Label.new()
	_status.custom_minimum_size.y = 22
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", TEXT_MUTED)
	footer.add_child(_status)
	var grip := Label.new()
	grip.text = "◢"
	grip.custom_minimum_size = Vector2(24, 22)
	grip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grip.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	grip.mouse_filter = Control.MOUSE_FILTER_STOP
	grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	grip.tooltip_text = "拖动右下角调整窗口大小"
	grip.gui_input.connect(_begin_geometry_drag.bind(grip, GeometryDrag.RESIZE))
	footer.add_child(grip)
	_fit_panel_to_viewport()


func _position_entry(at_home: bool, initialize: bool = false) -> void:
	if not initialize and _home_entry == at_home:
		return
	_home_entry = at_home
	_entry_grab_at = Vector2.INF
	if at_home:
		_open_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_open_button.offset_left = -160
		_open_button.offset_right = 160
		_open_button.offset_top = 114
		_open_button.offset_bottom = 168
		_open_button.add_theme_font_size_override("font_size", 18)
		_open_button.add_theme_color_override("font_color", Color("#231a0d"))
		_open_button.add_theme_color_override("font_hover_color", Color("#231a0d"))
		for state in ["normal", "hover", "pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("#efd09a") if state == "hover" else Color("#d7ad6c")
			style.set_corner_radius_all(7)
			_open_button.add_theme_stylebox_override(state, style)
		_fit_entry_to_viewport()
		return
	_open_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_open_button.offset_left = -215
	_open_button.offset_right = -24
	_open_button.offset_top = 125
	_open_button.offset_bottom = 163
	_open_button.remove_theme_font_size_override("font_size")
	_open_button.remove_theme_color_override("font_color")
	_open_button.remove_theme_color_override("font_hover_color")
	for state in ["normal", "hover", "pressed"]:
		_open_button.remove_theme_stylebox_override(state)
	_fit_entry_to_viewport()


func _begin_entry_drag(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_entry_grab_at = _open_button.get_global_transform() * event.position
		_entry_grab_offset = _entry_grab_at - _open_button.position
		_entry_moved = false


func _handle_entry_drag(event: InputEvent) -> bool:
	if not _open_button.visible:
		_entry_grab_at = Vector2.INF
		return false
	if event is InputEventMouseMotion:
		if not _entry_moved and event.position.distance_to(_entry_grab_at) < ENTRY_DRAG_THRESHOLD:
			return false
		_entry_moved = true
		_place_entry(event.position - _entry_grab_offset)
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_entry_grab_at = Vector2.INF
		if _entry_moved:
			_entry_settings.set_value("entry", _entry_context(), _open_button.position / _entry_bounds().max(Vector2.ONE))
			_entry_settings.save(ENTRY_SETTINGS)
	return false


func _on_entry_pressed() -> void:
	if not _entry_moved:
		_toggle_panel()


func _entry_context() -> String:
	return "home" if _home_entry else "battle"


func _entry_bounds() -> Vector2:
	return (get_viewport().get_visible_rect().size - _open_button.size).max(Vector2.ZERO)


func _fit_entry_to_viewport() -> void:
	var saved = _entry_settings.get_value("entry", _entry_context(), Vector2.INF)
	if saved is Vector2 and saved.is_finite():
		_place_entry(saved * _entry_bounds())


func _place_entry(at: Vector2) -> void:
	var button_size := _open_button.size
	_open_button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_open_button.size = button_size
	_open_button.position = at.clamp(Vector2.ZERO, _entry_bounds())


func _build_lan_tab() -> void:
	var path := OS.get_executable_path().get_base_dir().path_join("Defilade-zh-CN/lan_assist.gd")
	if not FileAccess.file_exists(path):
		return
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(path)
	if script.reload() != OK or not script.can_instantiate():
		push_error("[Defilade LAN] Could not load the LAN panel.")
		return
	_lan = script.new() as Node
	_lan.name = "LanAssist"
	add_child(_lan)
	_lan_index = _tabs.get_tab_count()
	_lan.call("setup", self, _add_scroll_tab(_tabs, "局域网联机"), _skirmish_maps)
	_tabs.set_tab_title(_lan_index, "局域网联机/混战")
	_tabs.set_tab_hidden(_lan_index, true)


func _add_scroll_tab(tabs: TabContainer, title: String, buttons: Array[Button] = []) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = title
	tabs.add_child(page)
	var scroll := ScrollContainer.new()
	scroll.name = "Content"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_force_pass_scroll_events = false
	page.add_child(scroll)
	var padding := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		padding.add_theme_constant_override("margin_" + edge, 10)
	padding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(padding)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	padding.add_child(rows)
	if not buttons.is_empty():
		page.add_child(HSeparator.new())
		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 8)
		page.add_child(actions)
		for button in buttons:
			actions.add_child(button)
	return rows


func _make_action(caption: String, callback: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 38
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	if primary:
		var colors := {"normal": "#c7a56c", "hover": "#e2be80", "pressed": "#a98751"}
		for state: String in colors:
			var style := StyleBoxFlat.new()
			style.bg_color = Color(colors[state])
			style.set_corner_radius_all(5)
			button.add_theme_stylebox_override(state, style)
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(state, Color("#1b2028"))
	return button


func _add_section(rows: VBoxContainer, title: String) -> void:
	if rows.get_child_count() > 0:
		rows.add_child(HSeparator.new())
	var label := Label.new()
	label.text = title
	label.add_theme_color_override("font_color", TEXT_ACCENT)
	label.add_theme_font_size_override("font_size", 15)
	rows.add_child(label)


func _add_form_row(rows: VBoxContainer, caption: String, input: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	rows.add_child(row)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 106
	label.add_theme_color_override("font_color", TEXT_MUTED)
	row.add_child(label)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if input is OptionButton:
		input.fit_to_longest_item = false
		input.clip_text = true
	row.add_child(input)
	return row


func _add_preparation_option(rows: VBoxContainer) -> SpinBox:
	var enabled := CheckButton.new()
	enabled.text = "准备时间"
	enabled.tooltip_text = "仅参战时生效。倒计时结束前敌方 AI 暂停行动，你可正常建造和调兵。"
	rows.add_child(enabled)
	var duration := SpinBox.new()
	duration.min_value = 1
	duration.max_value = 300
	duration.step = 1
	duration.value = 60
	duration.suffix = "秒"
	var row := _add_form_row(rows, "准备时长", duration)
	row.hide()
	enabled.toggled.connect(func(active: bool) -> void: row.visible = active)
	return duration


func _add_assault_option(rows: VBoxContainer) -> void:
	var option := OptionButton.new()
	for entry: Array in ASSAULT_PLAYS:
		option.add_item(str(entry[0]))
	option.select(_assault_default_index)
	_assault_options.append(option)
	option.item_selected.connect(func(index: int) -> void:
		_assault_default_index = index
		for control in _assault_options:
			control.select(index))
	_add_form_row(rows, "新班组战术", option)


func _build_battle_tab(rows: VBoxContainer) -> void:
	_add_section(rows, "战况")
	_balance_line = Label.new()
	_balance_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_balance_line)

	_add_section(rows, "战场控制")
	_pause_button = Button.new()
	_pause_button.text = "暂停战斗  F7"
	_pause_button.custom_minimum_size.y = 38
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.pressed.connect(_toggle_pause)
	rows.add_child(_pause_button)

	var speed_row := HBoxContainer.new()
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 0.5
	_speed_slider.max_value = 5.0
	_speed_slider.step = 0.25
	_speed_slider.value = 1.0
	_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_slider.editable = false
	_speed_slider.value_changed.connect(_set_match_speed)
	speed_row.add_child(_speed_slider)
	_speed_readout = Label.new()
	_speed_readout.text = "1×"
	_speed_readout.custom_minimum_size.x = 48
	speed_row.add_child(_speed_readout)
	_add_form_row(rows, "对局速度", speed_row)

	_reveal_fog_button = Button.new()
	_reveal_fog_button.text = "揭开战争迷雾"
	_reveal_fog_button.custom_minimum_size.y = 38
	_reveal_fog_button.focus_mode = Control.FOCUS_NONE
	_reveal_fog_button.pressed.connect(_reveal_fog)
	rows.add_child(_reveal_fog_button)

	_add_section(rows, "资源与恢复")
	var resources := HBoxContainer.new()
	rows.add_child(resources)
	_give_button = Button.new()
	_give_button.text = "补给 +500"
	_give_button.custom_minimum_size.y = 38
	_give_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_give_button.focus_mode = Control.FOCUS_NONE
	_give_button.pressed.connect(_give_resources.bind(SUPPLY_BONUS, 0.0))
	resources.add_child(_give_button)
	_reserve_button = Button.new()
	_reserve_button.text = "兵力储备 +50"
	_reserve_button.custom_minimum_size.y = 38
	_reserve_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reserve_button.focus_mode = Control.FOCUS_NONE
	_reserve_button.pressed.connect(_give_resources.bind(0.0, MANPOWER_BONUS))
	resources.add_child(_reserve_button)

	_heal_button = Button.new()
	_heal_button.text = "恢复我方步兵和载具生命"
	_heal_button.custom_minimum_size.y = 38
	_heal_button.focus_mode = Control.FOCUS_NONE
	_heal_button.pressed.connect(_heal_units)
	rows.add_child(_heal_button)

	_auto_supply = CheckButton.new()
	_auto_supply.text = "自动补充补给与兵力储备"
	_auto_supply.tooltip_text = "目标为 1200 补给和 40 兵力储备，受本关储备上限约束。"
	_auto_supply.focus_mode = Control.FOCUS_NONE
	_auto_supply.toggled.connect(func(_enabled: bool) -> void: _refresh())
	rows.add_child(_auto_supply)


func _build_deployment_tab(rows: VBoxContainer) -> void:
	_add_section(rows, "增援归属")
	_deploy_target = OptionButton.new()
	_deploy_target.item_selected.connect(func(_index: int) -> void:
		if _awaiting_point:
			_awaiting_point = false
			_status.text = "已切换增援归属。请重新发起点选部署。"
		_refresh())
	_add_form_row(rows, "增援给", _deploy_target)
	_field_count = Label.new()
	_field_count.add_theme_color_override("font_color", TEXT_MUTED)
	rows.add_child(_field_count)

	_click_deploy = CheckButton.new()
	_click_deploy.text = "在地图上点选生成位置"
	_click_deploy.tooltip_text = "打开后按「一键部署」或「增加场上人数」，再到战场里点一处地面。"
	rows.add_child(_click_deploy)

	_add_section(rows, "步兵增援")
	var troop_row := HBoxContainer.new()
	_add_form_row(rows, "兵种及人数", troop_row)
	_troop_type = OptionButton.new()
	_troop_type.fit_to_longest_item = false
	_troop_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for entry: Array in TROOPS:
		_troop_type.add_item(entry[0])
	troop_row.add_child(_troop_type)
	_troop_count = SpinBox.new()
	_troop_count.min_value = 1
	_troop_count.max_value = 24
	_troop_count.step = 1
	_troop_count.value = 6
	_troop_count.suffix = "名"
	_troop_count.select_all_on_focus = true
	_troop_count.custom_minimum_size.x = 76
	troop_row.add_child(_troop_count)

	_troop_button = Button.new()
	_troop_button.text = "增加场上人数"
	_troop_button.custom_minimum_size.y = 35
	_troop_button.pressed.connect(_request_personnel)
	rows.add_child(_troop_button)
	_deployment_tactics = VBoxContainer.new()
	rows.add_child(_deployment_tactics)
	_add_section(_deployment_tactics, "班组战术")
	_add_assault_option(_deployment_tactics)
	var assault_note := Label.new()
	assault_note.text = "应用于开局与新部署的班组。突击栏可逐个调整。"
	assault_note.add_theme_color_override("font_color", TEXT_MUTED)
	assault_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	assault_note.add_theme_font_size_override("font_size", 12)
	_deployment_tactics.add_child(assault_note)
	_add_section(rows, "载具、班组与组合")

	_equipment_side = OptionButton.new()
	_equipment_side.add_item("增援归属阵营")
	for label: String in FACTION_NAMES:
		_equipment_side.add_item(label)
	_equipment_side.item_selected.connect(func(_index: int) -> void: _refresh())
	_add_form_row(rows, "浏览阵营", _equipment_side)

	_deploy_type = OptionButton.new()
	_deploy_type.fit_to_longest_item = false
	_deploy_type.item_selected.connect(func(_index: int) -> void: _refresh())
	_add_form_row(rows, "部署项目", _deploy_type)
	_deploy_hint = Label.new()
	_deploy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_deploy_hint.add_theme_font_size_override("font_size", 13)
	_deploy_hint.add_theme_color_override("font_color", TEXT_MUTED)
	rows.add_child(_deploy_hint)
func _build_skirmish_tab(rows: VBoxContainer) -> void:
	_add_section(rows, "对战设置")
	_match_mode = OptionButton.new()
	_match_mode.add_item("玩家对电脑")
	_match_mode.add_item("电脑对电脑（观战）")
	_add_form_row(rows, "对战方式", _match_mode)
	_map_options = OptionButton.new()
	for map: Dictionary in _skirmish_maps:
		_map_options.add_item(str(map["name"]))
	_add_form_row(rows, "地图", _map_options)
	_map_options.item_selected.connect(func(_index: int) -> void:
		_update_matchups()
		_refresh_map_size())

	_matchup_options = OptionButton.new()
	_add_form_row(rows, "对战阵营", _matchup_options)
	_update_matchups()

	_map_size_options = OptionButton.new()
	_map_size_options.add_item("小 · 标准")
	_map_size_options.add_item("大 · 更多地面")
	_add_form_row(rows, "地图尺寸", _map_size_options)
	_map_size_note = Label.new()
	_map_size_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_size_note.add_theme_font_size_override("font_size", 12)
	_map_size_note.add_theme_color_override("font_color", TEXT_MUTED)
	rows.add_child(_map_size_note)
	_refresh_map_size()

	_add_section(rows, "对局规则")
	_add_tickets_row(rows, false)
	_skirmish_prep = _add_preparation_option(rows)
	_ai_options = OptionButton.new()
	for entry: Array in AI_GENERALS:
		_ai_options.add_item(str(entry[0]))
	_add_form_row(rows, "AI 指挥官", _ai_options)
	_add_assault_option(rows)

	_drones_toggle = CheckButton.new()
	_drones_toggle.text = "启用无人机"
	_drones_toggle.button_pressed = true
	rows.add_child(_drones_toggle)

	_start_without_fog = CheckButton.new()
	_start_without_fog.text = "开局关闭战争迷雾"
	rows.add_child(_start_without_fog)
	_match_mode.item_selected.connect(func(mode: int) -> void:
		_start_without_fog.disabled = mode == 1)


func _build_generator_tab(rows: VBoxContainer) -> void:
	_add_section(rows, "地形参数")
	_gen_biome = OptionButton.new()
	for entry: Array in GEN_BIOMES:
		_gen_biome.add_item(str(entry[0]))
	_add_form_row(rows, "季节", _gen_biome)

	_gen_size = OptionButton.new()
	_gen_size.add_item("小 · 约 1.1 km")
	_gen_size.add_item("中 · 约 1.5 km")
	_gen_size.add_item("大 · 约 2.2 km")
	_gen_size.select(1)
	_add_form_row(rows, "尺寸", _gen_size)

	var gen_grid := GridContainer.new()
	gen_grid.columns = 4
	gen_grid.add_theme_constant_override("h_separation", 10)
	gen_grid.add_theme_constant_override("v_separation", 6)
	rows.add_child(gen_grid)
	_gen_cities = _gen_spin(gen_grid, "城市", 2, 1)
	var has_industry := DirAccess.dir_exists_absolute("res://Assets/Industrial")
	_gen_industry = _gen_spin(gen_grid, "工业区", 1, int(has_industry))
	_gen_industry.editable = has_industry
	if not has_industry:
		_gen_industry.tooltip_text = "当前试玩包缺少工业区建筑资源。"
	_gen_towns = _gen_spin(gen_grid, "城镇", 7, 2)
	_gen_rivers = _gen_spin(gen_grid, "河流", 2, 1)
	_gen_hills = _gen_spin(gen_grid, "丘陵", 2, 1)
	_gen_woods = _gen_spin(gen_grid, "林地", 2, 2)
	_gen_hills.tooltip_text = "丘陵强度 · 无、少、多"
	_gen_woods.tooltip_text = "林地密度 · 少、中、多"

	_gen_limit_note = Label.new()
	_gen_limit_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gen_limit_note.add_theme_font_size_override("font_size", 13)
	_gen_limit_note.add_theme_color_override("font_color", TEXT_ACCENT)
	rows.add_child(_gen_limit_note)

	_gen_starts = OptionButton.new()
	for entry: Array in GEN_STARTS:
		_gen_starts.add_item(str(entry[0]))
	_add_form_row(rows, "起始布局", _gen_starts)

	var seed_row := HBoxContainer.new()
	_add_form_row(rows, "地图种子", seed_row)
	_gen_seed = LineEdit.new()
	_gen_seed.placeholder_text = "留空使用随机种子"
	_gen_seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gen_seed.text_changed.connect(func(_text: String) -> void: _refresh_gen_preview())
	seed_row.add_child(_gen_seed)
	var seed_button := Button.new()
	seed_button.text = "随机"
	seed_button.pressed.connect(func() -> void:
		_gen_seed.text = _random_seed()
		_refresh_gen_preview())
	seed_row.add_child(seed_button)

	_gen_preview = Label.new()
	_gen_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gen_preview.add_theme_font_size_override("font_size", 13)
	_add_form_row(rows, "地图码", _gen_preview)

	_gen_preview_rect = TextureRect.new()
	_gen_preview_rect.custom_minimum_size = Vector2(0, 232)
	_gen_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_gen_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_gen_preview_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rows.add_child(_gen_preview_rect)

	_gen_preview_note = Label.new()
	_gen_preview_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gen_preview_note.add_theme_font_size_override("font_size", 13)
	_gen_preview_note.add_theme_color_override("font_color", TEXT_MUTED)
	_gen_preview_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(_gen_preview_note)

	_add_section(rows, "对战设置")
	_gen_player = OptionButton.new()
	for entry: Array in GEN_SIDES:
		_gen_player.add_item(str(entry[0]))
	_add_form_row(rows, "我方阵营", _gen_player)
	_gen_enemy = OptionButton.new()
	for entry: Array in GEN_SIDES:
		_gen_enemy.add_item(str(entry[0]))
	_gen_enemy.select(1)
	_add_form_row(rows, "敌方阵营", _gen_enemy)
	_gen_player.item_selected.connect(func(side: int) -> void:
		_gen_enemy.select(1 - side)
		_refresh_gen_preview())
	_gen_enemy.item_selected.connect(func(side: int) -> void:
		_gen_player.select(1 - side)
		_refresh_gen_preview())

	_add_tickets_row(rows, true)
	_generator_prep = _add_preparation_option(rows)
	_gen_ai = OptionButton.new()
	for entry: Array in AI_GENERALS:
		_gen_ai.add_item(str(entry[0]))
	_add_form_row(rows, "AI 指挥官", _gen_ai)
	_add_assault_option(rows)

	_gen_spectate = CheckButton.new()
	_gen_spectate.text = "电脑对电脑（我只观战）"
	rows.add_child(_gen_spectate)

	_gen_infantry = CheckButton.new()
	_gen_infantry.text = "纯步兵（无载具 / 无重火力）"
	rows.add_child(_gen_infantry)

	_gen_drones = CheckButton.new()
	_gen_drones.text = "启用无人机"
	_gen_drones.button_pressed = true
	rows.add_child(_gen_drones)

	_gen_nofog = CheckButton.new()
	_gen_nofog.text = "开局关闭战争迷雾"
	rows.add_child(_gen_nofog)
	_gen_spectate.toggled.connect(func(on: bool) -> void:
		_gen_nofog.disabled = on)

	_gen_biome.item_selected.connect(func(_index: int) -> void:
		_refresh_gen_preview())
	_gen_size.item_selected.connect(func(index: int) -> void:
		_gen_cities.max_value = 3 if index == 2 else 2
		_gen_industry.max_value = 2 if index == 2 else 1
		_gen_towns.max_value = [4, 7, 9][index]
		_refresh_gen_preview())
	_gen_starts.item_selected.connect(func(_index: int) -> void:
		_refresh_gen_preview())
	_refresh_gen_preview()

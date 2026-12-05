extends Node

const NET_HASH := "b78bd6e86d30a7fdc5ed6e96e71af165"
const STOCK_BUILDS := {
	"282cbce075dcd44110d0bf9560ae02bf": ["0766865b576765302471d0c184793125", "bb408ff72668de756a41f70f41b97ffa"],
	"7c0aecdb6902fc5a421d9f2bccae24f7": ["0766865b576765302471d0c184793125", "bb408ff72668de756a41f70f41b97ffa"],
	"84ad08ccbe5a6dde3f1569594bea070b": ["5436850940bb9e159155ad9686b73928", "5a80ac856874b2a0cf7d56f064e18234"],
	"f0e2e31bcb582623a7bbddf780fa6dcf": ["5436850940bb9e159155ad9686b73928", "5a80ac856874b2a0cf7d56f064e18234"],
}
const STANDARD_GUESTS := 3
const EXPANDED_GUESTS := 7
const FFA_LAYOUT := 1
const EXPANDED_LAYOUT := 2
const PORT := 24650
const DNS_TIMEOUT_MS := 10000
const PLAYER_ID_LIMIT := 24
const PLAYER_ID_SETTINGS := "user://defilade_assist_lan.cfg"
const ORIGINAL_LAN_MAPS := [0, 3, 4, 5]
const STANDARD_ORDER := [0, 1, 2, 3]
const EXPANDED_ORDER := [0, 1, 4, 6, 2, 3, 5, 7]
const ARMIES := ["蓝方（西方）", "红方（东方）"]
const SIDE_NAMES := ["第一队", "第二队", "第三队", "第四队"]

enum Seat { HOST, PLAYER, COMPUTER, CLOSED }
enum Room { NONE, HOST, GUEST }

var _room := Room.NONE
var _started := false
var _building := false
var _compatible := true
var _expanded_room := false
var _join_deadline := 0
var _dns_id := IP.RESOLVER_INVALID_ID
var _dns_host := ""
var _dns_port := 0
var _dns_deadline := 0
var _hostname_pattern := RegEx.create_from_string(
	"^(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.)*[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.?$")
var _session: Net
var _assist: Node
var _cheats: Node
var _battle: Node
var _status: Label
var _summary: Label
var _map: OptionButton
var _maps: Array
var _tickets: SpinBox
var _unit_cap: SpinBox
var _ally_supply: OptionButton
var _ally_supply_row: HBoxContainer
var _speed_row: HBoxContainer
var _speed_slider: HSlider
var _speed_readout: Label
var _layout: OptionButton
var _player_id: LineEdit
var _player_id_pattern := RegEx.create_from_string("^[A-Za-z0-9]{1,24}$")
var _previous_name := ""
var _address: LineEdit
var _port: SpinBox
var _host: Button
var _join: Button
var _leave: Button
var _start: Button
var _host_controls: VBoxContainer
var _seat_rows: Array[HBoxContainer] = []
var _seat_title: Array[Label] = []
var _seat_player: Array[Label] = []
var _seat_role: Array[OptionButton] = []
var _seat_army: Array[OptionButton] = []


func setup(assist: Node, rows: VBoxContainer, maps: Array) -> void:
	_assist = assist
	_maps = maps
	var build: Array = STOCK_BUILDS.get(FileAccess.get_md5("res://scripts/core/game.gdc"), [])
	_compatible = (not build.is_empty() and FileAccess.get_md5("res://scripts/core/net.gdc") == NET_HASH
			and FileAccess.get_md5("res://scripts/core/net_game.gdc") == build[0]
			and FileAccess.get_md5("res://scripts/core/match_config.gdc") == build[1])
	rows.add_child(_label("支持局域网和公网 UDP 映射。可安排真人与电脑席位。"))
	_player_id = LineEdit.new()
	_player_id.placeholder_text = "留空时使用游戏默认名称"
	_player_id.tooltip_text = "1–24 位英文字母或数字。建房或加入前可修改。"
	_player_id.max_length = PLAYER_ID_LIMIT
	var settings := ConfigFile.new()
	if settings.load(PLAYER_ID_SETTINGS) == OK:
		var saved := str(settings.get_value("lan", "player_id", ""))
		if _player_id_pattern.search(saved) != null:
			_player_id.text = saved
	_assist.call("_add_form_row", rows, "联机 ID", _player_id)
	var entry := HBoxContainer.new()
	rows.add_child(entry)
	_address = LineEdit.new()
	_address.placeholder_text = "房主 IPv4 或映射域名"
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_child(_address)
	_port = SpinBox.new()
	_port.min_value = 1
	_port.max_value = 65535
	_port.value = PORT
	_port.tooltip_text = "UDP 端口"
	entry.add_child(_port)

	var actions := HBoxContainer.new()
	rows.add_child(actions)
	_host = _button(actions, "建立房间", func() -> void: open_room(int(_port.value)))
	_join = _button(actions, "加入房间", func() -> void: join_room(_address.text, int(_port.value)))
	_leave = _button(actions, "离开房间", _leave_room)
	_status = _label("等待房主建房，或输入房主地址加入。")
	rows.add_child(_status)
	_summary = _label("")
	rows.add_child(_summary)
	_cheats = _load_helper("lan_cheats.gd", "LanCheats")
	if _cheats != null:
		_cheats.call("setup", self, _assist, rows)
	_battle = _load_helper("lan_battle.gd", "LanBattle")
	_build_speed_row(rows)

	_host_controls = VBoxContainer.new()
	_host_controls.add_theme_constant_override("separation", 8)
	rows.add_child(_host_controls)
	_layout = OptionButton.new()
	_layout.add_item("组队 · 两队各最多两席")
	_layout.add_item("混战 · 三到四队独立交战")
	_layout.add_item("扩展组队 · 两队各最多四席")
	_assist.call("_add_form_row", _host_controls, "对局", _layout)
	_layout.item_selected.connect(_refresh_layout)
	_map = OptionButton.new()
	_assist.call("_add_form_row", _host_controls, "地图", _map)
	_map.item_selected.connect(func(_index: int) -> void: refresh())
	_tickets = SpinBox.new()
	_tickets.min_value = 50
	_tickets.max_value = 3000
	_tickets.step = 1
	_tickets.value = 150
	_tickets.suffix = "票"
	_tickets.tooltip_text = "每队起始票数。默认 150。"
	_assist.call("_add_form_row", _host_controls, "每队票数", _tickets)
	_unit_cap = SpinBox.new()
	_unit_cap.min_value = 120
	_unit_cap.max_value = 1200
	_unit_cap.step = 1
	_unit_cap.value = clampi(MenCap.limit(), 120, 1200)
	_unit_cap.suffix = "人"
	_unit_cap.tooltip_text = "可输入 120–1200。按每队场上及排队中的步兵合计。"
	_assist.call("_add_form_row", _host_controls, "步兵上限", _unit_cap)
	_ally_supply = OptionButton.new()
	for percent in [50, 75, 100, 125, 150, 175, 200, 250, 300]:
		_ally_supply.add_item("%d%%" % percent, percent)
	_ally_supply.select(2)
	_ally_supply.tooltip_text = "调整有真人队友的电脑席位的开局补给和补给车收入。对真人席位和全电脑阵营无效。"
	_ally_supply_row = _assist.call("_add_form_row", _host_controls, "友军 AI 补给", _ally_supply)

	for index in range(8):
		var seat := HBoxContainer.new()
		_host_controls.add_child(seat)
		_seat_rows.append(seat)
		var identity := VBoxContainer.new()
		identity.custom_minimum_size.x = 112
		identity.add_theme_constant_override("separation", 2)
		seat.add_child(identity)
		var title := _label("")
		identity.add_child(title)
		_seat_title.append(title)
		var name_label := Label.new()
		name_label.clip_text = true
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.add_theme_font_size_override("font_size", 13)
		identity.add_child(name_label)
		_seat_player.append(name_label)
		var role := OptionButton.new()
		role.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if index == 0:
			role.add_item("房主", Seat.HOST)
			role.disabled = true
		else:
			role.add_item("玩家", Seat.PLAYER)
			role.add_item("电脑", Seat.COMPUTER)
			role.add_item("关闭", Seat.CLOSED)
			role.select(2 if index >= 6 else (0 if index == 2 else 1))
			role.item_selected.connect(func(_item: int) -> void: refresh())
		seat.add_child(role)
		_seat_role.append(role)
		var army := OptionButton.new()
		for team in range(ARMIES.size()):
			army.add_item(ARMIES[team], team)
		army.select(_group_team(index))
		seat.add_child(army)
		_seat_army.append(army)
	var first_row := _seat_rows[0].get_index()
	for position in EXPANDED_ORDER.size():
		_host_controls.move_child(_seat_rows[EXPANDED_ORDER[position]], first_row + position)

	_host_controls.add_child(_label("玩家按加入顺序填入从上到下的玩家席，席位下方显示对应 ID。"))
	_start = _button(_host_controls, "开始局域网对局", start_round)
	_refresh_layout(0)
	if not _compatible:
		_status.text = "当前游戏构建未适配联机。"
	refresh()


func available() -> bool:
	return _room != Room.NONE or _menu_game() != null


func at_main_menu() -> bool:
	return _menu_game() != null


func is_network_game() -> bool:
	return Net.role != Net.Role.OFF


func game_for_cheats() -> Game:
	var game := _live_game()
	return game if game != null and not game.match_over else null


func _live_game() -> Game:
	if not _started or _building or _room == Room.NONE or Net.role == Net.Role.OFF or LoadSlices.active:
		return null
	if _room == Room.GUEST and (_session.stage != Net.Stage.LIVE or _session.hold_game):
		return null
	var game := get_tree().current_scene as Game
	if (not is_instance_valid(game) or game.tester_menu != null or game.cfg == null or game.cfg.backdrop
			or not is_instance_valid(game.supply) or not is_instance_valid(game.arena)):
		return null
	return game


func refresh() -> void:
	if _status == null:
		return
	var game := _menu_game()
	if _dns_id != IP.RESOLVER_INVALID_ID:
		_poll_dns(game)
	if _room == Room.HOST and _started and not _building and game != null:
		_leave_room()
	var resolving := _dns_id != IP.RESOLVER_INVALID_ID
	var idle := _room == Room.NONE and not resolving
	_host.disabled = not (_compatible and idle and game != null)
	_join.disabled = _host.disabled
	_port.editable = idle
	_address.editable = idle
	_player_id.editable = idle
	_layout.disabled = _room == Room.HOST and _expanded_room
	_layout.set_item_disabled(EXPANDED_LAYOUT, _room == Room.HOST and not _expanded_room)
	_leave.visible = not idle and not _started
	_leave.text = "取消连接" if resolving else "离开房间"
	_host_controls.visible = _room != Room.GUEST and not _started
	if _cheats != null:
		_cheats.call("refresh", _compatible and _room != Room.GUEST and (_room == Room.HOST or game != null))
	if _battle != null:
		var live := _live_game()
		_battle.call("refresh", live)
		_speed_row.visible = live != null and not live.match_over
		_speed_slider.editable = bool(_battle.call("can_set_speed"))
		var speed := float(_battle.call("match_speed"))
		_speed_slider.set_value_no_signal(speed)
		_speed_readout.text = str(speed) + "×"

	if _host_controls.visible:
		_refresh_seat_players(_ready_peers())
		_ally_supply_row.visible = _has_mixed_team()
	if _room == Room.HOST and not _started:
		var peers := _ready_peers()
		var names := PackedStringArray()
		for id in peers:
			names.append(str(_session.clients[id].name))
		var problem := _start_problem(peers)
		var detail := "席位已就绪。" if problem.is_empty() else "等待席位就绪。"
		if not names.is_empty():
			detail = "玩家：" + "、".join(names)
		_summary.text = "已进入房间 %d / %d 人。%s" % [
			1 + peers.size(), 1 + _guest_capacity(), detail,
		]
		_start.disabled = not _compatible or _building or not problem.is_empty()
		_start.tooltip_text = problem
		if not problem.is_empty():
			_summary.text += "\n" + problem
	elif _room == Room.GUEST and _session != null:
		if (not _started and _join_deadline > 0 and _session.stage == Net.Stage.CONNECTING
				and Time.get_ticks_msec() >= _join_deadline):
			_session.stop("连接超时，请检查地址、UDP 端口和房主的转发或防火墙设置。")
			return
		if _session.stage == Net.Stage.WAITING:
			_join_deadline = 0
			_status.text = "已加入 %s 的房间，等待房主开局。" % _session.host_name
		if not _started and _session.stage in [Net.Stage.BUILDING, Net.Stage.LIVE]:
			_started = true
			_join_deadline = 0
			_assist.call("_hide_for_lan_match")
		_summary.text = "" if not _started else "返回游戏的暂停菜单可离开对局。"
	else:
		_start.disabled = true
		_summary.text = "" if _room == Room.NONE else "返回游戏的暂停菜单可离开对局。"


func open_room(port: int) -> void:
	var game := _menu_game()
	if not _can_connect(game) or not _valid_player_id():
		return
	_session = Net.session
	_check_schema(game)
	_apply_player_id()
	_expanded_room = _layout.selected == EXPANDED_LAYOUT
	var error := _open_expanded_room(port) if _expanded_room else _session.host(port, false, false)
	if error != OK:
		_expanded_room = false
		_restore_player_id()
		_status.text = "无法建立房间。UDP %d：%s" % [port, error_string(error)]
		return
	_save_player_id()
	_session.host_versus = false
	_attach(Room.HOST)
	var address := _host_ipv4(IP.get_local_interfaces())
	if address.is_empty():
		_status.text = "房间已建立，UDP %d。请查看已连接的 Wi-Fi 或以太网网卡的 IPv4 地址。" % port
	else:
		_status.text = "房间已建立。房主 IPv4  %s   ·   UDP %d" % [address, port]
	refresh()


func _open_expanded_room(port: int) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_server(port, EXPANDED_GUESTS)
	if result != OK:
		return result
	ReplayRec.solo_close("the game went online")
	_session.set("_port", port)
	_session.call("_attach", peer)
	Net.role = Net.Role.HOST
	_session.my_id = 1
	_session.stage = Net.Stage.LIVE
	_session.call("_start_beacon")
	return OK


func join_room(raw_address: String, port: int) -> void:
	var game := _menu_game()
	if not _can_connect(game) or not _valid_player_id():
		return
	var endpoint := raw_address.strip_edges()
	if port < 1 or port > 65535:
		_status.text = "请输入 1–65535 范围内的 UDP 端口。"
		return
	if _is_ipv4(endpoint):
		_connect_to(game, endpoint, endpoint, port)
	elif endpoint.length() <= 253 and _hostname_pattern.search(endpoint) != null:
		_dns_id = IP.resolve_hostname_queue_item(endpoint, IP.TYPE_IPV4)
		if _dns_id == IP.RESOLVER_INVALID_ID:
			_status.text = "无法开始解析域名 %s。" % endpoint
			return
		_dns_host = endpoint
		_dns_port = port
		_dns_deadline = Time.get_ticks_msec() + DNS_TIMEOUT_MS
		_status.text = "正在解析 %s 的 IPv4 地址…" % endpoint
	else:
		_status.text = "请输入 IPv4 或域名，UDP 端口填在旁边的端口栏。"
	refresh()


func _can_connect(game: Game) -> bool:
	return (_compatible and _room == Room.NONE and _dns_id == IP.RESOLVER_INVALID_ID
			and game != null and Net.role == Net.Role.OFF)


func _poll_dns(game: Game) -> void:
	if game == null or Net.role != Net.Role.OFF:
		_clear_dns()
		return
	var state := IP.get_resolve_item_status(_dns_id)
	if state == IP.RESOLVER_STATUS_WAITING and Time.get_ticks_msec() < _dns_deadline:
		return
	var address := IP.get_resolve_item_address(_dns_id) if state == IP.RESOLVER_STATUS_DONE else ""
	_clear_dns()
	if _is_ipv4(address):
		_connect_to(game, address, _dns_host, _dns_port)
	else:
		_status.text = "无法解析 %s 的 IPv4 地址，请检查域名或直接输入映射的公网 IPv4。" % _dns_host


func _clear_dns() -> void:
	if _dns_id != IP.RESOLVER_INVALID_ID:
		IP.erase_resolve_item(_dns_id)
		_dns_id = IP.RESOLVER_INVALID_ID


func _exit_tree() -> void:
	_clear_dns()


func _connect_to(game: Game, address: String, endpoint: String, port: int) -> void:
	_session = Net.session
	_check_schema(game)
	_apply_player_id()
	var error := _session.join(address, port)
	if error != OK:
		_restore_player_id()
		_status.text = "无法连接房主：%s" % error_string(error)
		return
	_save_player_id()
	_attach(Room.GUEST)
	_join_deadline = Time.get_ticks_msec() + (15000 if Net.local_address(address) else 30000)
	_status.text = "正在连接 %s:%d…" % [endpoint, port]


func _valid_player_id() -> bool:
	if _player_id.text.is_empty() or _player_id_pattern.search(_player_id.text) != null:
		return true
	_status.text = "联机 ID 仅限英文字母和数字，最多 %d 位。" % PLAYER_ID_LIMIT
	return false


func _apply_player_id() -> void:
	_previous_name = _session.my_name
	if not _player_id.text.is_empty():
		_session.my_name = _player_id.text


func _restore_player_id() -> void:
	if is_instance_valid(_session):
		_session.my_name = _previous_name


func _save_player_id() -> void:
	var settings := ConfigFile.new()
	settings.set_value("lan", "player_id", _player_id.text)
	settings.save(PLAYER_ID_SETTINGS)


func start_round() -> void:
	if _room != Room.HOST or _started or _building or _session == null:
		return
	var game := _menu_game()
	if game == null:
		return
	var peers := _ready_peers()
	var problem := _start_problem(peers)
	if not problem.is_empty():
		_status.text = problem
		return
	var cfg := _configure_round(game, peers)
	var ally_supply := _ally_supply.get_selected_id() if _has_mixed_team() else 100
	if _battle != null:
		_battle.call("configure_unit_cap", int(_unit_cap.value))
		_battle.call("configure_ally_supply", ally_supply)
	_started = true
	_building = true
	_refuse_new_players(true)
	_status.text = "已开始，等待各端加载同一张地图。"
	_assist.call("_hide_for_lan_match")
	print("[Defilade LAN] starting seats: teams=", cfg.teams,
		" factions=", cfg.factions, " human=", _session.human_sides,
		" forces=", _session.side_forces, " computer=", _session.ai_forces, " ally_supply=", ally_supply, "%")
	await game.net_build_match(cfg)
	_building = false


func _configure_round(game: Game, peers: Array[int]) -> MatchConfig:
	var cfg := MatchConfig.new()
	cfg.mode = MatchConfig.Mode.RTS
	cfg.map_seed = randi_range(0, 999999)
	cfg.graphics = game.cfg.graphics
	cfg.fps_cap = game.cfg.fps_cap
	cfg.rts_fog = true
	cfg.rts_rules = MatchConfig.RtsRules.CONQUEST
	cfg.rts_tickets = int(_tickets.value)
	var map_id := _map.get_selected_id()
	MapPick.configure(cfg, map_id, 1)

	var ffa := _layout.selected == FFA_LAYOUT
	var team_armies: Array = []
	var forces: Array = []
	var humans: Array = []
	var ai: Array = []
	for index in range(2 if not ffa else 4):
		forces.append(0)
		humans.append(false)
		ai.append(0)
	if not ffa:
		team_armies = [_seat_army[0].get_selected_id(), _seat_army[2].get_selected_id()]

	var next_team := 0
	var next_guest := 0
	var seat_place := {}
	for slot: int in _seat_order():
		var role := _seat_role[slot].get_selected_id()
		if role == Seat.CLOSED:
			continue
		var team := next_team if ffa else _group_team(slot)
		if ffa:
			team_armies.append(_seat_army[slot].get_selected_id())
			next_team += 1
		var force: int = forces[team]
		forces[team] = force + 1
		var seat := MatchSeats.seat_name(team, force)
		seat_place[seat] = force
		if role == Seat.COMPUTER:
			ai[team] = int(ai[team]) | (1 << force)
			continue
		humans[team] = true
		if role == Seat.HOST:
			_session.my_team = team
			_session.my_force = force
		else:
			var id := peers[next_guest]
			next_guest += 1
			_session.clients[id]["seat"] = seat
			_session.clients[id]["team"] = team
			_session.clients[id]["force"] = force

	var sides := next_team if ffa else 2
	forces.resize(sides)
	humans.resize(sides)
	ai.resize(sides)
	cfg.set_seats(sides, 1 if ffa else 2)
	if _layout.selected == EXPANDED_LAYOUT:
		# The stock lobby clamps set_seats() to three per side. Our explicit
		# ENet roster carries four real forces per side in the match offer.
		cfg.side_seats = 4
	cfg.factions = team_armies
	# The stock commander needs versus disabled when both teams contain human and AI seats.
	cfg.versus = ai.count(0) == sides
	_session.human_sides = humans
	_session.side_forces = forces
	_session.ai_forces = ai
	_session.seat_place = seat_place
	return cfg


func _start_problem(peers: Array[int]) -> String:
	if _map.selected < 0:
		return "请选择一张地图。"
	var slots := 0
	var second_team := 0
	var guest_slots := 0
	for i: int in _seat_order():
		var role := _seat_role[i].get_selected_id()
		if role != Seat.CLOSED:
			slots += 1
			if _group_team(i) == 1:
				second_team += 1
		if role == Seat.PLAYER:
			guest_slots += 1
	if _layout.selected == FFA_LAYOUT and slots < 3:
		return "混战需要至少三支队伍。"
	if _layout.selected != FFA_LAYOUT and second_team == 0:
		return "组队对局两队都需要至少一个席位。"
	if peers.size() != guest_slots or _session.clients.size() != peers.size():
		return "已进入的访客需与「玩家」席位数一致。没有访客时，可将其余席位设为电脑或关闭。"
	return ""


func _ready_peers() -> Array[int]:
	var peers: Array[int] = []
	if _session != null:
		for id in _session.clients:
			if _session.clients[id].stage == Net.Stage.WAITING:
				peers.append(id)
	return peers


func _refresh_seat_players(peers: Array[int]) -> void:
	var next_guest := 0
	for slot: int in _seat_order():
		var name := ""
		match _seat_role[slot].get_selected_id():
			Seat.HOST:
				name = _session.my_name if _room == Room.HOST else _player_id.text
				if name.is_empty():
					name = "房主"
			Seat.PLAYER:
				name = str(_session.clients[peers[next_guest]].name) if next_guest < peers.size() else "等待加入"
				next_guest += 1
		_seat_player[slot].visible = not name.is_empty()
		_seat_player[slot].text = name
		_seat_player[slot].tooltip_text = name


func _attach(room: Room) -> void:
	_room = room
	_session.closed.connect(_closed)
	_session.peers_changed.connect(_peers_changed)
	if _cheats != null:
		_cheats.call("attach", _session, room == Room.HOST)
	if _battle != null:
		_battle.call("attach", _session, room == Room.HOST)


func _closed(reason: String) -> void:
	if _session != null:
		_session.closed.disconnect(_closed)
		_session.peers_changed.disconnect(_peers_changed)
		_restore_player_id()
	_room = Room.NONE
	_expanded_room = false
	_started = false
	_join_deadline = 0
	if _cheats != null:
		_cheats.call("detach")
	if _battle != null:
		_battle.call("detach")
	_status.text = "已离开局域网房间。" if reason.is_empty() else reason
	refresh()


func _load_helper(filename: String, node_name: String) -> Node:
	var path := OS.get_executable_path().get_base_dir().path_join("Defilade-zh-CN").path_join(filename)
	if not FileAccess.file_exists(path):
		return null
	var script := GDScript.new()
	script.source_code = FileAccess.get_file_as_string(path)
	if script.reload() != OK or not script.can_instantiate():
		push_error("[Defilade LAN] Could not load " + filename)
		return null
	var helper := script.new() as Node
	helper.name = node_name
	add_child(helper)
	return helper


func _leave_room() -> void:
	if _dns_id != IP.RESOLVER_INVALID_ID:
		_clear_dns()
		_status.text = "已取消连接。"
		refresh()
	elif _session != null and _room != Room.NONE:
		_session.stop("已离开局域网房间。")


func _peers_changed() -> void:
	_update_capacity.call_deferred()


func _update_capacity() -> void:
	if _room == Room.HOST and not _started:
		var peers := _ready_peers()
		var cap := _guest_capacity()
		for index in range(cap, peers.size()):
			_session.call("_reject", peers[index], "局域网房间已满。")
		_refuse_new_players(_session.clients.size() >= cap)
	refresh()


func _refuse_new_players(enabled: bool) -> void:
	# Net owns a separate SceneMultiplayer and attaches this ENet peer to it.
	var peer := _session.get("_peer") as MultiplayerPeer
	if peer != null:
		peer.refuse_new_connections = enabled


func _menu_game() -> Game:
	var game := get_tree().current_scene as Game
	if not is_instance_valid(game) or not is_instance_valid(game.tester_menu) or not is_instance_valid(Net.session):
		return null
	return game


func _check_schema(game: Game) -> void:
	var net := game.get_node_or_null("NetGame")
	if net != null:
		net.call("_check_schema")


func _is_ipv4(address: String) -> bool:
	return address.is_valid_ip_address() and not address.contains(":")


func _host_ipv4(interfaces: Array) -> String:
	var best := ""
	var best_rank := -1
	for info: Dictionary in interfaces:
		var label := str(info.get("friendly", "")).to_lower()
		var rank := 0
		for prefix in ["ethernet", "以太网", "eth", "enp", "eno", "ens"]:
			if label.begins_with(prefix):
				rank = 2
				break
		for prefix in ["wlan", "wi-fi", "wifi", "无线", "wlp"]:
			if label.begins_with(prefix):
				rank = 3
				break
		var virtual := false
		for token in ["virtual", "loopback", "pseudo", "bluetooth", "蓝牙", "vmware", "vbox",
				"vethernet", "hyper-v", "direct", "tunnel", "tailscale", "vpn", "tap-", "wintun", "wireguard"]:
			if token in label:
				virtual = true
				break
		if virtual or rank <= best_rank:
			continue
		for address: String in info.get("addresses", []):
			if not address.is_valid_ip_address() or ":" in address:
				continue
			var octet := int(address.get_slice(".", 0))
			var second := int(address.get_slice(".", 1))
			if octet == 10 or (octet == 172 and second >= 16 and second <= 31) or (octet == 192 and second == 168):
				best = address
				best_rank = rank
				break
	return best


func _refresh_layout(index: int) -> void:
	var selection := _map.get_selected_id()
	_map.clear()
	for data: Dictionary in _maps:
		var map_id := int(data["id"])
		if not ORIGINAL_LAN_MAPS.has(map_id):
			if not MapPick.offered(map_id) or not MapPick.plays(MatchConfig.Mode.RTS, map_id):
				continue
		_map.add_item(str(data["name"]), map_id)
		if map_id == selection:
			_map.select(_map.item_count - 1)
	if selection < 0:
		for i in _map.item_count:
			if _map.get_item_id(i) == 0:
				_map.select(i)
				break
	for slot in range(_seat_title.size()):
		_seat_rows[slot].visible = _seat_order().has(slot)
		if not _seat_rows[slot].visible:
			continue
		var place := (slot >> 1) + 1 if slot >= 4 else slot % 2 + 1
		_seat_title[slot].text = SIDE_NAMES[slot] if index == FFA_LAYOUT else SIDE_NAMES[_group_team(slot)] + " · " + str(place)
		_seat_army[slot].visible = index == FFA_LAYOUT or slot == 0 or slot == 2
	refresh()


func _seat_order() -> Array:
	return EXPANDED_ORDER if _layout.selected == EXPANDED_LAYOUT else STANDARD_ORDER


func _has_mixed_team() -> bool:
	if _layout.selected == FFA_LAYOUT:
		return false
	var human_teams := 0
	var ai_teams := 0
	for slot: int in _seat_order():
		var team_bit := 1 << _group_team(slot)
		match _seat_role[slot].get_selected_id():
			Seat.HOST, Seat.PLAYER: human_teams |= team_bit
			Seat.COMPUTER: ai_teams |= team_bit
	return (human_teams & ai_teams) != 0


func _guest_capacity() -> int:
	return EXPANDED_GUESTS if _expanded_room else STANDARD_GUESTS


func _group_team(slot: int) -> int:
	return slot % 2 if slot >= 4 else slot >> 1


func _build_speed_row(rows: VBoxContainer) -> void:
	var controls := HBoxContainer.new()
	_speed_slider = HSlider.new()
	_speed_slider.min_value = 0.5
	_speed_slider.max_value = 5.0
	_speed_slider.step = 0.25
	_speed_slider.value = 1.0
	_speed_slider.editable = false
	_speed_slider.tooltip_text = "由房主调整，所有玩家使用相同速度。"
	_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_slider.value_changed.connect(func(speed: float) -> void:
		if _battle != null:
			_battle.call("set_speed", speed))
	controls.add_child(_speed_slider)
	_speed_readout = _label("1×")
	_speed_readout.custom_minimum_size.x = 48
	controls.add_child(_speed_readout)
	_speed_row = _assist.call("_add_form_row", rows, "联机速度", controls)
	_speed_row.hide()


func _label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _button(parent: Container, value: String, clicked: Callable) -> Button:
	var action := Button.new()
	action.text = value
	action.custom_minimum_size.y = 38
	action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action.pressed.connect(clicked)
	parent.add_child(action)
	return action

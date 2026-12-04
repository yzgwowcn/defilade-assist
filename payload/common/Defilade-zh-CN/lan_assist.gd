extends Node

const NET_HASH := "b78bd6e86d30a7fdc5ed6e96e71af165"
const STOCK_BUILDS := {
	"282cbce075dcd44110d0bf9560ae02bf": ["0766865b576765302471d0c184793125", "bb408ff72668de756a41f70f41b97ffa"],
	"7c0aecdb6902fc5a421d9f2bccae24f7": ["0766865b576765302471d0c184793125", "bb408ff72668de756a41f70f41b97ffa"],
	"84ad08ccbe5a6dde3f1569594bea070b": ["5436850940bb9e159155ad9686b73928", "5a80ac856874b2a0cf7d56f064e18234"],
}
const MAX_GUESTS := 3
const PORT := 24650
const DNS_TIMEOUT_MS := 10000
const PLAYER_ID_LIMIT := 24
const PLAYER_ID_SETTINGS := "user://defilade_assist_lan.cfg"
const LAN_MAPS := [0, 3, 4, 5]
const ARMIES := ["蓝方（西方）", "红方（东方）"]
const SIDE_NAMES := ["第一队", "第二队", "第三队", "第四队"]

enum Seat { HOST, PLAYER, COMPUTER, CLOSED }
enum Room { NONE, HOST, GUEST }

var _room := Room.NONE
var _started := false
var _building := false
var _compatible := true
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
var _seat_title: Array[Label] = []
var _seat_role: Array[OptionButton] = []
var _seat_army: Array[OptionButton] = []


func setup(assist: Node, rows: VBoxContainer, maps: Array) -> void:
	_assist = assist
	var build: Array = STOCK_BUILDS.get(FileAccess.get_md5("res://scripts/core/game.gdc"), [])
	_compatible = (not build.is_empty() and FileAccess.get_md5("res://scripts/core/net.gdc") == NET_HASH
			and FileAccess.get_md5("res://scripts/core/net_game.gdc") == build[0]
			and FileAccess.get_md5("res://scripts/core/match_config.gdc") == build[1])
	rows.add_child(_label("最多四个席位，可安排真人与电脑。支持局域网和公网 UDP 映射。"))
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

	_host_controls = VBoxContainer.new()
	_host_controls.add_theme_constant_override("separation", 8)
	rows.add_child(_host_controls)
	_layout = OptionButton.new()
	_layout.add_item("组队 · 两队各最多两席")
	_layout.add_item("混战 · 三到四队独立交战")
	_assist.call("_add_form_row", _host_controls, "对局", _layout)
	_layout.item_selected.connect(_refresh_layout)
	_map = OptionButton.new()
	for data: Dictionary in maps:
		var id := int(data["id"])
		if LAN_MAPS.has(id):
			_map.add_item(str(data["name"]), id)
	_assist.call("_add_form_row", _host_controls, "地图", _map)
	_map.item_selected.connect(func(_index: int) -> void: refresh())

	for index in range(4):
		var seat := HBoxContainer.new()
		_host_controls.add_child(seat)
		var title := _label("")
		title.custom_minimum_size.x = 105
		seat.add_child(title)
		_seat_title.append(title)
		var role := OptionButton.new()
		role.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if index == 0:
			role.add_item("房主", Seat.HOST)
			role.disabled = true
		else:
			role.add_item("玩家", Seat.PLAYER)
			role.add_item("电脑", Seat.COMPUTER)
			role.add_item("关闭", Seat.CLOSED)
			role.select(0 if index == 2 else 1)
			role.item_selected.connect(func(_item: int) -> void: refresh())
		seat.add_child(role)
		_seat_role.append(role)
		var army := OptionButton.new()
		for team in range(ARMIES.size()):
			army.add_item(ARMIES[team], team)
		army.select(0 if index < 2 else 1)
		seat.add_child(army)
		_seat_army.append(army)

	_host_controls.add_child(_label("玩家按加入顺序分配到标为「玩家」的席位，房主设置阵营。"))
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
	_leave.visible = not idle and not _started
	_leave.text = "取消连接" if resolving else "离开房间"
	_host_controls.visible = _room != Room.GUEST and not _started
	if _cheats != null:
		_cheats.call("refresh", _compatible and _room != Room.GUEST and (_room == Room.HOST or game != null))
	if _battle != null:
		_battle.call("refresh", _live_game())

	if _room == Room.HOST and not _started:
		var peers := _ready_peers()
		var names := PackedStringArray()
		for id in peers:
			names.append(str(_session.clients[id].name))
		var problem := _start_problem(peers)
		var detail := "席位已就绪。" if problem.is_empty() else "等待席位就绪。"
		if not names.is_empty():
			detail = "玩家：" + "、".join(names)
		_summary.text = "已进入房间 %d / 4 人。%s" % [
			1 + peers.size(), detail,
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
	var error := _session.host(port, false, false)
	if error != OK:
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
	_started = true
	_building = true
	_refuse_new_players(true)
	_status.text = "已开始，等待各端加载同一张地图。"
	_assist.call("_hide_for_lan_match")
	print("[Defilade LAN] starting seats: teams=", cfg.teams,
		" factions=", cfg.factions, " human=", _session.human_sides,
		" forces=", _session.side_forces, " computer=", _session.ai_forces)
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
	cfg.rts_tickets = 150
	var map_id := _map.get_selected_id()
	MapPick.configure(cfg, map_id, 1)

	var ffa := _layout.selected == 1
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
	for slot in range(_seat_role.size()):
		var role := _seat_role[slot].get_selected_id()
		if role == Seat.CLOSED:
			continue
		var team := next_team if ffa else slot >> 1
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
	for i in range(_seat_role.size()):
		var role := _seat_role[i].get_selected_id()
		if role != Seat.CLOSED:
			slots += 1
			if i >= 2:
				second_team += 1
		if role == Seat.PLAYER:
			guest_slots += 1
	if _layout.selected == 1 and slots < 3:
		return "混战需要至少三支队伍。"
	if _layout.selected == 0 and second_team == 0:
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
		for index in range(MAX_GUESTS, peers.size()):
			_session.call("_reject", peers[index], "局域网房间已满（最多四人）。")
		_refuse_new_players(_session.clients.size() >= MAX_GUESTS)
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
	for slot in range(_seat_title.size()):
		_seat_title[slot].text = SIDE_NAMES[slot] if index == 1 else SIDE_NAMES[slot >> 1] + " · " + str(slot % 2 + 1)
		_seat_army[slot].visible = index == 1 or slot % 2 == 0
	refresh()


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

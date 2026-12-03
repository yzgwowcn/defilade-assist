extends Node

const PACKET_KIND := 126
const WIRE_VERSION := 1
const COOLDOWN_MS := 300
const SUPPLY_BONUS := 500.0
const MEN_BONUS := 50.0
const RIFLEMEN := [0, 0, 0, 0, 0, 0]

enum Message { POLICY, REQUEST, RESULT }
enum Action { SUPPLY, RESERVES, HEAL, INFANTRY, VEHICLE }
enum Result { APPLIED, DISABLED, UNAVAILABLE, COOLDOWN }

var _lan: Node
var _assist: Node
var _session: Net
var _owner := false
var _allowed := false
var _policy_known := false
var _next_request: Dictionary = {}
var _switch: CheckButton
var _policy: Label
var _actions: VBoxContainer
var _feedback: Label
var _buttons: Array[Button] = []


func setup(lan: Node, assist: Node, rows: VBoxContainer) -> void:
	_lan = lan
	_assist = assist
	_switch = CheckButton.new()
	_switch.text = "允许多人作弊"
	_switch.tooltip_text = "房主开启后，玩家可使用下方的局域网作弊项。"
	_switch.toggled.connect(_set_permission)
	rows.add_child(_switch)
	_policy = _label()
	rows.add_child(_policy)
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 6)
	rows.add_child(_actions)
	var resources := HBoxContainer.new()
	_actions.add_child(resources)
	_add_action(resources, "补给 +500", Action.SUPPLY)
	_add_action(resources, "兵力储备 +50", Action.RESERVES)
	_add_action(_actions, "恢复本席位的步兵和载具", Action.HEAL)
	_add_action(_actions, "基地增援 6 名步枪兵", Action.INFANTRY)
	_add_action(_actions, "基地增援 1 辆主战坦克", Action.VEHICLE)
	_feedback = _label()
	_actions.add_child(_feedback)


func attach(session: Net, owner: bool) -> void:
	_owner = owner
	if Net.Msg.values().has(PACKET_KIND) or session.handlers.has(PACKET_KIND):
		push_warning("[Defilade LAN] LAN cheat message is already in use.")
		return
	_session = session
	_allowed = owner and _switch.button_pressed
	_policy_known = owner
	session.handlers[PACKET_KIND] = _receive
	if owner:
		session.client_live.connect(_send_policy)


func detach() -> void:
	if is_instance_valid(_session):
		if _session.handlers.get(PACKET_KIND) == _receive:
			_session.handlers.erase(PACKET_KIND)
		if _session.client_live.is_connected(_send_policy):
			_session.client_live.disconnect(_send_policy)
	_session = null
	_owner = false
	_allowed = false
	_policy_known = false
	_next_request.clear()
	_switch.set_pressed_no_signal(false)
	_feedback.text = ""


func refresh(can_configure: bool) -> void:
	_switch.visible = can_configure
	_switch.disabled = _session == null and _owner
	_policy.visible = _session != null
	_policy.text = "开局后同步房主的作弊设置。"
	if _policy_known:
		_policy.text = "房主已允许多人作弊。" if _allowed else "房主已关闭多人作弊。"
	var game := _lan.call("game_for_cheats") as Game
	_actions.visible = _allowed and game != null
	for button in _buttons:
		button.disabled = game == null or not _allowed


func request_action(action: int) -> void:
	if not _allowed or _session == null or _lan.call("game_for_cheats") == null:
		return
	if _owner:
		_apply_request(1, action)
	else:
		var packet := _make_packet(Message.REQUEST)
		packet.put_u8(action)
		_session.send(packet, 1)


func _set_permission(enabled: bool) -> void:
	if not _owner or _session == null or Net.role != Net.Role.HOST:
		return
	_allowed = enabled
	_feedback.text = ""
	_send_policy(0)


func _send_policy(peer: int) -> void:
	var packet := _make_packet(Message.POLICY)
	packet.put_u8(int(_allowed))
	_session.send(packet, peer)


func _receive(peer: int, packet: StreamPeerBuffer) -> void:
	if packet.get_available_bytes() < 2 or packet.get_u8() != WIRE_VERSION:
		return
	var message := packet.get_u8()
	if message == Message.REQUEST and _owner and peer > 1 and packet.get_available_bytes() == 1:
		_apply_request(peer, packet.get_u8())
	elif not _owner and peer == 1:
		if message == Message.POLICY and packet.get_available_bytes() == 1:
			_allowed = packet.get_u8() == 1
			_policy_known = true
			_feedback.text = ""
		elif message == Message.RESULT and packet.get_available_bytes() == 4:
			_show_result(packet.get_u8(), packet.get_u8(), packet.get_u16())


func _apply_request(peer: int, action: int) -> void:
	if not _owner or Net.role != Net.Role.HOST or not Action.values().has(action):
		return
	if not _allowed:
		_respond(peer, action, Result.DISABLED)
		return
	var game := _lan.call("game_for_cheats") as Game
	if game == null:
		_respond(peer, action, Result.UNAVAILABLE)
		return
	var seat := Vector2i(game.player_team, game.player_force)
	if peer > 1:
		var record: Dictionary = _session.clients.get(peer, {})
		if record.get("stage") != Net.Stage.LIVE:
			return
		seat = Vector2i(int(record.get("team", -1)), int(record.get("force", -1)))
	if not _valid_seat(game, seat):
		_respond(peer, action, Result.UNAVAILABLE)
		return
	var now := Time.get_ticks_msec()
	if now < int(_next_request.get(peer, 0)):
		_respond(peer, action, Result.COOLDOWN)
		return
	_next_request[peer] = now + COOLDOWN_MS
	var amount := _apply_action(game, seat, action)
	_respond(peer, action, Result.APPLIED if amount >= 0 else Result.UNAVAILABLE, maxi(amount, 0))


func _valid_seat(game: Game, seat: Vector2i) -> bool:
	if seat.x < 0 or seat.x >= _session.side_forces.size() or seat.x >= _session.ai_forces.size():
		return false
	return (
		seat.y >= 0 and seat.y < int(_session.side_forces[seat.x])
		and game.human_team(seat.x) and not ThreeSides.is_out(seat.x)
		and (int(_session.ai_forces[seat.x]) & (1 << seat.y)) == 0
	)


func _apply_action(game: Game, seat: Vector2i, action: int) -> int:
	var supply := game.supply
	match action:
		Action.SUPPLY:
			var before := supply.balance(seat.x, seat.y)
			supply.credit(seat.x, SUPPLY_BONUS, seat.y)
			return roundi(supply.balance(seat.x, seat.y) - before)
		Action.RESERVES:
			if not SupplyNet.manpower_enabled():
				return -1
			var before := supply.men(seat.x, seat.y)
			supply.credit_men(seat.x, MEN_BONUS, seat.y)
			return roundi(supply.men(seat.x, seat.y) - before)
		Action.HEAL:
			var counts: Vector2i = _assist.call("_heal_seat", game, seat.x, seat.y)
			return counts.x + counts.y
		Action.INFANTRY, Action.VEHICLE:
			return _reinforce(game, seat, action == Action.VEHICLE)
	return -1


func _reinforce(game: Game, seat: Vector2i, vehicle: bool) -> int:
	if get_tree().paused:
		return -1
	var anchor: Vector3 = StartBase.sites.get(seat, Vector3.INF)
	if not anchor.is_finite():
		anchor = _assist.call("_deployment_anchor", game, game.supply, seat.x)
	var spots: Array[Vector3] = _assist.call("_spots_near", game, game.supply, anchor, 1)
	if spots.is_empty():
		return -1
	var previous_force := SupplyNet.ordering_force
	SupplyNet.ordering_force = seat.y
	if vehicle:
		var kind := 7 if game.cfg.faction_of(seat.x) == 0 else 12
		var hull := game.spawn_rts_vehicle(seat.x, spots[0], kind)
		SupplyNet.ordering_force = previous_force
		return int(is_instance_valid(hull))
	var first := game.soldiers.size()
	var squad := game.call("_spawn_squad", seat.x, game.squads.size(), spots[0], RIFLEMEN) as Squad
	if squad != null:
		squad.player = true
	_assist.call("_assign_new_troops", game, seat.x, seat.y, first)
	SupplyNet.ordering_force = previous_force
	return game.soldiers.size() - first


func _respond(peer: int, action: int, result: Result, amount: int = 0) -> void:
	if peer == 1:
		_show_result(action, result, amount)
		return
	var packet := _make_packet(Message.RESULT)
	packet.put_u8(action)
	packet.put_u8(result)
	packet.put_u16(clampi(amount, 0, 65535))
	_session.send(packet, peer)


func _show_result(action: int, result: int, amount: int) -> void:
	match result:
		Result.DISABLED:
			_feedback.text = "房主已关闭多人作弊。"
		Result.UNAVAILABLE:
			_feedback.text = "本局暂时无法执行该操作。"
		Result.COOLDOWN:
			_feedback.text = "操作太快，请稍后再试。"
		Result.APPLIED:
			var texts := ["补给增加 %d。", "兵力储备增加 %d。", "已恢复 %d 个单位。",
				"已增援 %d 名步枪兵。", "已增援 %d 辆坦克。"]
			if action >= 0 and action < texts.size():
				_feedback.text = texts[action] % amount


func _make_packet(message: Message) -> StreamPeerBuffer:
	var packet := Net.packet(PACKET_KIND)
	packet.put_u8(WIRE_VERSION)
	packet.put_u8(message)
	return packet


func _add_action(parent: Container, title: String, action: Action) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 36
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(request_action.bind(action))
	parent.add_child(button)
	_buttons.append(button)


func _label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

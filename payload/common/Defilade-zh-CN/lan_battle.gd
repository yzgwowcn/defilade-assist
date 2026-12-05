extends Node

const HOST_SEAT_KEY := "defilade_lan_host_seat"
const UNIT_CAP_KEY := "defilade_lan_unit_cap"
const AI_FORTIFICATION_SEAT := &"defilade_ai_fortification_seat"
const MIN_UNIT_CAP := 120
const MAX_UNIT_CAP := 1200
const MIN_SPEED_STEPS := 2
const MAX_SPEED_STEPS := 20
const SPEED_PACKET := 125
const SPEED_READY := 0
const SPEED_CHANGED := 1

var _session: Net
var _owner := false
var _native_offer: Callable
var _host_seat := Vector2i(-1, -1)
var _tactics_supply_id := 0
var _tactics_plan_at: Dictionary = {}
var _ai_payer: Dictionary = {}
var _stock_roster: TeamRoster
var _roster: LanRoster
var _unit_cap := 0
var _unit_cap_before := -1
var _ally_supply_percent := 100
var _ally_supply_net: SupplyNet
var _speed_available := false
var _speed_sent_ready := false
var _speed_peers: Dictionary = {}
var _speed_steps := 4
var _speed_before := 0.0
var _speed_live := false


class LanRoster extends TeamRoster:
	var host_seat := Vector2i(-1, -1)

	func rows_now() -> Array:
		var session := Net.session
		var rows: Array = []
		if session == null or game == null:
			return rows
		var mine := Vector2i(game.player_team, game.player_force)
		_add_row(rows, mine, session.my_name, true, Net.is_host())
		if Net.is_client():
			_add_row(rows, host_seat, session.host_name, false, true)
		for person: Dictionary in NetRoster.people(game):
			var seat := Vector2i(int(person.get("side", -1)), int(person.get("force", -1)))
			_add_row(rows, seat, str(person.get("name", "玩家")), false, false)
		for team in range(mini(session.ai_forces.size(), session.side_forces.size())):
			if team >= session.human_sides.size() or not session.human_sides[team]:
				continue
			var mask := int(session.ai_forces[team])
			for force in range(int(session.side_forces[team])):
				if mask & (1 << force):
					_add_row(rows, Vector2i(team, force), "电脑指挥官", false, false, true)
		return rows

	func _add_row(rows: Array, seat: Vector2i, caption: String, mine: bool, host: bool, computer: bool = false) -> void:
		if seat.x < 0 or seat.x >= game.cfg.teams or seat.y < 0:
			return
		for row: Dictionary in rows:
			if row.side == seat.x and row.force == seat.y:
				return
		rows.append({
			"side": seat.x, "force": seat.y, "open": false,
			"name": caption.left(32), "me": mine, "host": host, "computer": computer,
			"col": Game.force_accent(seat.x, seat.y), "out": ThreeSides.is_out(seat.x),
		})

	func _versus() -> bool:
		for row: Dictionary in rows_now():
			if row.side != game.player_team and not row.get("computer", false):
				return true
		return false


func attach(session: Net, owner: bool) -> void:
	_session = session
	_owner = owner
	if owner:
		_native_offer = session.describe_match
		session.describe_match = _describe_round
	else:
		session.match_offered.connect(_read_host_seat)
	_speed_available = not Net.Msg.values().has(SPEED_PACKET) and not session.handlers.has(SPEED_PACKET)
	if _speed_available:
		session.handlers[SPEED_PACKET] = _receive_speed


func detach() -> void:
	if is_instance_valid(_session):
		if _owner and _session.describe_match == _describe_round:
			_session.describe_match = _native_offer
		elif not _owner and _session.match_offered.is_connected(_read_host_seat):
			_session.match_offered.disconnect(_read_host_seat)
		if _session.handlers.get(SPEED_PACKET) == _receive_speed:
			_session.handlers.erase(SPEED_PACKET)
	_restore_speed()
	if _unit_cap_before >= 0:
		MenCap.set_limit(_unit_cap_before)
	_unit_cap_before = -1
	_unit_cap = 0
	_disconnect_ally_supply()
	_ally_supply_percent = 100
	_speed_available = false
	_speed_sent_ready = false
	_speed_peers.clear()
	_speed_steps = 4
	_speed_live = false
	_session = null
	_owner = false
	_native_offer = Callable()
	_host_seat = Vector2i(-1, -1)
	_tactics_supply_id = 0
	_tactics_plan_at.clear()
	_ai_payer.clear()
	_restore_roster()


func _describe_round() -> Dictionary:
	if not _native_offer.is_valid():
		return {}
	var desc: Dictionary = _native_offer.call()
	if not desc.is_empty():
		desc[HOST_SEAT_KEY] = [_session.my_team, _session.my_force]
		if _unit_cap > 0:
			desc[UNIT_CAP_KEY] = _unit_cap
	return desc


func _read_host_seat(desc: Dictionary) -> void:
	var seat = desc.get(HOST_SEAT_KEY)
	if seat is Array and seat.size() == 2 and seat[0] is int and seat[1] is int:
		_host_seat = Vector2i(seat[0], seat[1])
	else:
		_host_seat = Vector2i(-1, -1)
	var limit = desc.get(UNIT_CAP_KEY)
	if limit is int:
		_set_unit_cap(limit)


func configure_unit_cap(limit: int) -> void:
	if _owner:
		_set_unit_cap(limit)


func configure_ally_supply(percent: int) -> void:
	if _owner:
		_ally_supply_percent = clampi(percent, 50, 300)


func _start_ally_supply(game: Game) -> void:
	if _ally_supply_percent == 100 or _ally_supply_net == game.supply:
		return
	_disconnect_ally_supply()
	_ally_supply_net = game.supply
	for team in range(mini(game.cfg.teams, _session.side_forces.size())):
		for force in range(int(_session.side_forces[team])):
			if _is_allied_ai_seat(team, force):
				_adjust_ally_supply(team, force, _ally_supply_net.balance(team, force))
	_ally_supply_net.delivered.connect(_on_ally_supply_delivery)


func _disconnect_ally_supply() -> void:
	if is_instance_valid(_ally_supply_net) and _ally_supply_net.delivered.is_connected(_on_ally_supply_delivery):
		_ally_supply_net.delivered.disconnect(_on_ally_supply_delivery)
	_ally_supply_net = null


func _is_allied_ai_seat(team: int, force: int) -> bool:
	return (team >= 0 and team < _session.human_sides.size() and _session.human_sides[team]
		and team < _session.side_forces.size() and team < _session.ai_forces.size()
		and force >= 0 and force < int(_session.side_forces[team])
		and (int(_session.ai_forces[team]) & (1 << force)) != 0)


func _on_ally_supply_delivery(base: Fob, amount: float) -> void:
	if _speed_live and is_instance_valid(base) and _is_allied_ai_seat(base.team, base.force):
		_adjust_ally_supply(base.team, base.force, amount)


func _adjust_ally_supply(team: int, force: int, amount: float) -> void:
	var difference := amount * (_ally_supply_percent - 100) / 100.0
	if difference > 0.0:
		_ally_supply_net.credit(team, difference, force)
	elif difference < 0.0:
		_ally_supply_net.spend(team, -difference, force)


func _set_unit_cap(limit: int) -> void:
	if limit < MIN_UNIT_CAP or limit > MAX_UNIT_CAP:
		return
	if _unit_cap_before < 0:
		_unit_cap_before = MenCap.limit()
	_unit_cap = limit
	MenCap.set_limit(limit)


func refresh(game: Game) -> void:
	_speed_live = game != null and not game.match_over
	if _speed_live:
		if _speed_available and not _owner and not _speed_sent_ready:
			_speed_sent_ready = true
			var packet := Net.packet(SPEED_PACKET)
			packet.put_u8(SPEED_READY)
			_session.send(packet, 1)
		_apply_speed()
	else:
		_restore_speed()
	if game == null:
		_restore_roster()
		return
	_install_roster(game)
	if _owner and _speed_live:
		_start_ally_supply(game)
		if not get_tree().paused:
			_tick_allies(game)


func can_set_speed() -> bool:
	if not (_owner and _speed_live and _speed_available):
		return false
	for peer in _session.clients:
		if not _speed_peers.has(peer):
			return false
	return true


func match_speed() -> float:
	return _speed_steps * 0.25


func set_speed(speed: float) -> void:
	if not can_set_speed():
		return
	_speed_steps = clampi(roundi(speed * 4.0), MIN_SPEED_STEPS, MAX_SPEED_STEPS)
	_apply_speed()
	_send_speed(0)


func _send_speed(peer: int) -> void:
	var packet := Net.packet(SPEED_PACKET)
	packet.put_u8(SPEED_CHANGED)
	packet.put_u8(_speed_steps)
	_session.send(packet, peer)


func _receive_speed(peer: int, packet: StreamPeerBuffer) -> void:
	if packet.get_available_bytes() < 1:
		return
	var message := packet.get_u8()
	if _owner and message == SPEED_READY and packet.get_available_bytes() == 0 and _session.clients.has(peer):
		_speed_peers[peer] = true
		_send_speed(peer)
	elif not _owner and peer == 1 and message == SPEED_CHANGED and packet.get_available_bytes() == 1:
		var steps := packet.get_u8()
		if steps >= MIN_SPEED_STEPS and steps <= MAX_SPEED_STEPS:
			_speed_steps = steps
			if _speed_live:
				_apply_speed()


func _apply_speed() -> void:
	if _speed_steps == 4:
		_restore_speed()
		return
	if _speed_before == 0.0:
		_speed_before = Engine.time_scale
	Engine.time_scale = match_speed()


func _restore_speed() -> void:
	if _speed_before > 0.0:
		Engine.time_scale = _speed_before
		_speed_before = 0.0


func _install_roster(game: Game) -> void:
	if is_instance_valid(_roster) and _roster.game != game:
		_restore_roster()
	if not is_instance_valid(_stock_roster):
		for control in get_tree().root.get_children():
			if control is TeamRoster and control.game == game:
				_stock_roster = control
				_stock_roster.set_process(false)
				_stock_roster.hide()
				break
	if not is_instance_valid(_roster):
		_roster = LanRoster.new()
		_roster.name = "LanTeamRoster"
		_roster.game = game
		game.add_child(_roster)
	_roster.host_seat = _host_seat


func _restore_roster() -> void:
	if is_instance_valid(_roster):
		_roster.hide()
		_roster.queue_free()
	_roster = null
	if is_instance_valid(_stock_roster):
		_stock_roster.set_process(true)
		_stock_roster.show()
	_stock_roster = null


func _tick_allies(game: Game) -> void:
	if not is_instance_valid(game.rts_commander) or not is_instance_valid(game.command) or not game.supply:
		return
	if game.supply.get_instance_id() != _tactics_supply_id:
		_tactics_supply_id = game.supply.get_instance_id()
		_tactics_plan_at.clear()
		_ai_payer.clear()
	for team in range(mini(game.cfg.teams, _session.ai_forces.size())):
		var mask := int(_session.ai_forces[team])
		if mask == 0 or not game.human_team(team) or ThreeSides.is_out(team) or not game.supply.split(team):
			continue
		if game.sim_time < float(_tactics_plan_at.get(team, 0.0)):
			continue
		var commander := game.rts_commander
		_tactics_plan_at[team] = game.sim_time + maxf(commander.general(team).replan, 0.5)
		var seats: Array[int] = []
		for force in range(int(_session.side_forces[team])):
			if mask & (1 << force):
				seats.append(force)
		if seats.is_empty():
			continue
		var turn := int(_ai_payer.get(team, 0)) % seats.size()
		_ai_payer[team] = turn + 1
		_run_mixed_commander(game, team, mask, seats[turn])


func _run_mixed_commander(game: Game, team: int, mask: int, payer: int) -> void:
	var net := game.supply
	var commander := game.rts_commander
	var squads := _scope_roster(game.squads, func(squad):
		return squad.team != team or _is_ai_squad(squad, team, mask))
	var soldiers := _scope_roster(game.soldiers, func(soldier):
		if soldier.team != team:
			return true
		if not _belongs_to_ai(soldier, team, mask):
			return false
		var squad = soldier.brain.squad if is_instance_valid(soldier.brain) else null
		return not is_instance_valid(squad) or game.squads.has(squad))
	var vehicles := _scope_roster(game.vehicles, _belongs_to_ai.bind(team, mask))
	var bases := _scope_roster(net.fobs, _belongs_to_ai.bind(team, mask))
	var posts := _scope_roster(net.posts, _belongs_to_ai.bind(team, mask))
	var facilities := _scope_roster(net.facilities, _belongs_to_ai.bind(team, mask))
	var fortifications := [game.nests, game.towers, game.bunkers]
	var held_fortifications: Array[Array] = []
	for roster: Array in fortifications:
		held_fortifications.append(_scope_roster(roster, func(fort):
			var seat := int(fort.get_meta(AI_FORTIFICATION_SEAT, -1))
			return fort.team != team or (seat >= 0 and bool(mask & (1 << seat)))))

	for squad: Squad in game.squads:
		if squad.team == team:
			squad.player = false
	for hull: Vehicle in game.vehicles:
		if hull.team == team:
			hull.player = false

	var previous_force := SupplyNet.ordering_force
	var tunnel_planner := commander.tunnel
	var tunnels := game.tunnels
	# Underground quarters have team ownership in this build.
	commander.tunnel = null
	game.tunnels = null
	GeneralRoster.enter(team)
	SupplyNet.ordering_force = payer
	for step in range(RtsCommander.Step.PIC_UNITS, RtsCommander.Step.BOARD):
		commander.call("_run_step", team, step)

	# The board must see both AI seats in one army. Native per-seat debit defaults
	# to the command seat when no ordering force is set.
	var control := game.command
	var control_team := control.team
	var control_force := control.force
	var control_spectating := control.spectating
	control.team = team
	control.force = payer
	control.spectating = false
	SupplyNet.ordering_force = -1
	var general := commander.effective(team)
	# Formations can retain references across passes, even when a member's seat changes.
	var army: RtsForce = commander.war.get("force")
	for group: Dictionary in army.get("_groups").get(team, []):
		group.secs = (group.secs as Array).filter(func(squad): return game.squads.has(squad))
		group.hulls = (group.hulls as Array).filter(func(hull): return game.vehicles.has(hull))
		if not game.vehicles.has(group.get("hind")):
			group["hind"] = null
	commander.call("_deal", team, general)
	var attacks: Array = commander.get("_attacks").get(team, [])
	var units: Array = commander.call("_my_squads", team)
	var focus: Vector3 = attacks[0].at if not attacks.is_empty() else commander.call("_fallback_focus", team)
	commander.armour.plan(team, general, focus, units)
	commander.fires.plan(team, general, attacks)
	if commander.air != null:
		commander.air.plan(team, general, attacks, units)
	commander.call("_place_ammo_trucks", team)
	control.spectating = control_spectating
	control.force = control_force
	control.team = control_team
	GeneralRoster.leave()
	SupplyNet.ordering_force = previous_force
	game.tunnels = tunnels
	commander.tunnel = tunnel_planner

	_restore_scoped_roster(game.squads, squads)
	_restore_scoped_roster(game.soldiers, soldiers)
	_restore_scoped_roster(game.vehicles, vehicles)
	_restore_scoped_roster(net.fobs, bases)
	_restore_scoped_roster(net.posts, posts)
	_restore_scoped_roster(net.facilities, facilities)
	for index in fortifications.size():
		var roster: Array = fortifications[index]
		for fort in roster:
			if is_instance_valid(fort) and fort.team == team and not fort.has_meta(AI_FORTIFICATION_SEAT):
				fort.set_meta(AI_FORTIFICATION_SEAT, payer)
		_restore_scoped_roster(roster, held_fortifications[index])


func _belongs_to_ai(unit, team: int, mask: int) -> bool:
	return unit.team != team or (unit.force >= 0 and bool(mask & (1 << unit.force)))


func _scope_roster(roster: Array, may_use: Callable) -> Array:
	var held: Array = []
	for index in range(roster.size() - 1, -1, -1):
		var unit = roster[index]
		if not is_instance_valid(unit) or not may_use.call(unit):
			held.append([index, unit])
			roster.remove_at(index)
	return held


func _restore_scoped_roster(roster: Array, held: Array) -> void:
	for index in range(held.size() - 1, -1, -1):
		var entry: Array = held[index]
		if is_instance_valid(entry[1]):
			roster.insert(mini(int(entry[0]), roster.size()), entry[1])


func _is_ai_squad(squad: Squad, team: int, mask: int) -> bool:
	if squad.team != team:
		return false
	var members: Array = squad.alive()
	if members.is_empty():
		return false
	for brain in members:
		if not is_instance_valid(brain.body) or not _belongs_to_ai(brain.body, team, mask):
			return false
	return true

extends Node

const HOST_SEAT_KEY := "defilade_lan_host_seat"
const AI_INTERVAL_MS := 1800
const MAX_AI_SQUADS := 4

var _session: Net
var _owner := false
var _native_offer: Callable
var _host_seat := Vector2i(-1, -1)
var _next_ai_tick := 0
var _stock_roster: TeamRoster
var _roster: LanRoster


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


func detach() -> void:
	if is_instance_valid(_session):
		if _owner and _session.describe_match == _describe_round:
			_session.describe_match = _native_offer
		elif not _owner and _session.match_offered.is_connected(_read_host_seat):
			_session.match_offered.disconnect(_read_host_seat)
	_session = null
	_owner = false
	_native_offer = Callable()
	_host_seat = Vector2i(-1, -1)
	_next_ai_tick = 0
	_restore_roster()


func _describe_round() -> Dictionary:
	if not _native_offer.is_valid():
		return {}
	var desc: Dictionary = _native_offer.call()
	if not desc.is_empty():
		desc[HOST_SEAT_KEY] = [_session.my_team, _session.my_force]
	return desc


func _read_host_seat(desc: Dictionary) -> void:
	var seat = desc.get(HOST_SEAT_KEY)
	if seat is Array and seat.size() == 2 and seat[0] is int and seat[1] is int:
		_host_seat = Vector2i(seat[0], seat[1])
	else:
		_host_seat = Vector2i(-1, -1)


func refresh(game: Game) -> void:
	if game == null:
		_restore_roster()
		return
	_install_roster(game)
	if _owner and not game.match_over and not get_tree().paused:
		_tick_allies(game)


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
	var now := Time.get_ticks_msec()
	if now < _next_ai_tick or not is_instance_valid(game.rts_commander):
		return
	_next_ai_tick = now + AI_INTERVAL_MS
	for team in range(mini(game.cfg.teams, _session.ai_forces.size())):
		if not game.human_team(team) or ThreeSides.is_out(team):
			continue
		var mask := int(_session.ai_forces[team])
		for force in range(int(_session.side_forces[team])):
			if mask & (1 << force):
				_play_seat(game, team, force)


func _play_seat(game: Game, team: int, force: int) -> void:
	var squad_count := _direct_squads(game, team, force)
	var base: Fob
	for fob: Fob in game.supply.fobs:
		if is_instance_valid(fob) and fob.team == team and fob.force == force and fob.built and fob.hp > 0.0:
			base = fob
			break
	if base == null:
		return
	var previous := SupplyNet.ordering_force
	SupplyNet.ordering_force = force
	_develop_base(game, team, force, base, squad_count)
	SupplyNet.ordering_force = previous


func _develop_base(game: Game, team: int, force: int, base: Fob, squad_count: int) -> void:
	var supply := game.supply
	var barracks: Facility
	var has_factory := false
	for facility: Facility in supply.facilities:
		if not is_instance_valid(facility) or facility.team != team or facility.force != force or facility.hp <= 0.0:
			continue
		if facility.kind == Facility.Kind.BARRACKS:
			barracks = facility
		elif facility.kind == Facility.Kind.FACTORY:
			has_factory = true
	var commander := game.rts_commander
	if barracks == null:
		_build_shed(commander, supply, team, base, Facility.Kind.BARRACKS)
		return
	if not barracks.built or not barracks.supplied() or barracks.queued() > 0:
		return
	if not has_factory and supply.balance(team, force) >= Facility.cost(Facility.Kind.FACTORY) + 100.0:
		if _build_shed(commander, supply, team, base, Facility.Kind.FACTORY):
			return
	if squad_count < MAX_AI_SQUADS:
		var unit := SquadCards.unit_of(SquadCards.index_of_tool(CommandLayer.Tool.SQ_RIFLES))
		var cost: float = commander.call("_unit_cost", Facility.Kind.BARRACKS, unit, team)
		if cost > 0.0 and supply.balance(team, force) >= cost:
			supply.train(team, Facility.Kind.BARRACKS, unit, cost, false, barracks)


func _build_shed(commander: RtsCommander, supply: SupplyNet, team: int, base: Fob, kind: int) -> bool:
	if supply.balance(team) < Facility.cost(kind):
		return false
	var position: Vector3 = commander.call("_ring_site", team, kind, [base])
	return position.is_finite() and supply.build_facility(position, team, kind) != null


func _direct_squads(game: Game, team: int, force: int) -> int:
	var count := 0
	for squad: Squad in game.squads:
		if not is_instance_valid(squad) or squad.team != team:
			continue
		var men := squad.alive()
		if men.is_empty():
			continue
		var owns_all := true
		for brain in men:
			if not is_instance_valid(brain.body) or brain.body.force != force:
				owns_all = false
				break
		if not owns_all:
			continue
		count += 1
		squad.player = false
		var target := _objective(game, team, squad.centre())
		if not target.is_finite():
			continue
		if squad.cmd == Squad.Cmd.CAPTURE and squad.cmd_at.distance_squared_to(target) < 1.0:
			continue
		squad.cmd = Squad.Cmd.CAPTURE
		squad.cmd_at = target
		squad.objective = target
		for brain in men:
			brain.clear_order()
	return count


func _objective(game: Game, team: int, from: Vector3) -> Vector3:
	var target := Vector3.INF
	var nearest := INF
	if game.supply.points != null:
		for point in game.supply.points.points:
			if point.holder == team:
				continue
			var distance := from.distance_squared_to(point.at)
			if distance < nearest:
				nearest = distance
				target = point.at
	if target.is_finite():
		return target
	for fob: Fob in game.supply.fobs:
		if not is_instance_valid(fob) or fob.team == team or not fob.built or fob.hp <= 0.0:
			continue
		var distance := from.distance_squared_to(fob.global_position)
		if distance < nearest:
			nearest = distance
			target = fob.global_position
	return target

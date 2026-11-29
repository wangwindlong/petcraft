extends Node
## Command gateway. RPC senders are mapped to profiles on the authority.
signal changed
signal notice(message: String)
const STORE = preload("res://core/profiles.gd")
const BATTLE = preload("res://core/encounter.gd")
const LOOK = preload("res://core/appearance.gd")
var avatar := {}
var appearances := {}
var avatar_file := ""
signal field_update(id: int, position: Vector3, heading: float)
signal field_exit(id: int)
const PORT := 24830
var mode := "offline"
var status := ""
var profile := {}
var battle := {}
var lobby := {}
var token := ""
var store = STORE.new()
var keys := {}
var profiles := {}
var last_sent := {}
var ready_peers := {}
var seats := []
var encounter
var expeditions := {}
var host_port := PORT
var countdown := 0.0
var peer: ENetMultiplayerPeer

func _ready() -> void:
	var identity := "user://keeper.key"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--profile="):
			var label := arg.trim_prefix("--profile=")
			identity = "user://keeper-%s.key" % label.sha256_text().left(16)
	token = FileAccess.get_file_as_string(identity).strip_edges() if FileAccess.file_exists(identity) else ""
	if token.length() != 64:
		token = Crypto.new().generate_random_bytes(32).hex_encode()
		var file := FileAccess.open(identity, FileAccess.WRITE)
		if file:
			file.store_string(token)
	avatar_file = "user://traveler-" + token.sha256_text() + ".json"
	if FileAccess.file_exists(avatar_file):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(avatar_file))
		if saved is Dictionary:
			avatar = LOOK.normalize(saved)
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_lost.bind("连接失败，请检查地址与端口。"))
	multiplayer.server_disconnected.connect(_lost.bind("与房主的连接已断开。"))
	multiplayer.peer_disconnected.connect(_departed)
	_local()

func _local() -> void:
	mode = "offline"
	_register(1, token)
	_publish()

func _clear() -> void:
	if peer:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		peer.close()
		peer = null
	appearances.clear()
	keys.clear()
	profiles.clear()
	last_sent.clear()
	ready_peers.clear()
	seats.clear()
	expeditions.clear()
	encounter = null
	countdown = 0
	battle = {}
	lobby = {}
	status = ""

func leave() -> void:
	_clear()
	_local()

func host(port: int = PORT, dedicated := false) -> Error:
	_clear()
	peer = ENetMultiplayerPeer.new()
	var error := peer.create_server(port, 2 if dedicated else 1)
	if error != OK:
		leave()
		return error
	multiplayer.server_relay = false
	multiplayer.multiplayer_peer = peer
	mode = "server" if dedicated else "host"
	host_port = port
	if not dedicated:
		_register(1, token)
	_publish()
	return OK

func join(address: String, port: int = PORT) -> Error:
	_clear()
	peer = ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		leave()
		return error
	mode = "client"
	status = "正在连接…"
	multiplayer.multiplayer_peer = peer
	changed.emit()
	return OK

func _connected() -> void:
	hello.rpc_id(1, token, avatar)

func _lost(message: String) -> void:
	if mode == "client":
		leave.call_deferred()
		notice.emit.call_deferred(message)

@rpc("any_peer","call_remote","reliable")
func hello(identity: String, look: Dictionary) -> void:
	if mode not in ["host","server"]:
		return
	var sender := multiplayer.get_remote_sender_id()
	if keys.has(sender):
		return
	if identity.length() != 64 or not identity.is_valid_hex_number() or identity in keys.values():
		rejected.rpc_id(sender, "身份无效或相同档案已在房内。请使用另一份训练师档案。")
		return
	_register(sender, identity,look)
	_publish()

@rpc("authority","call_remote","reliable")
func rejected(message: String) -> void:
	_lost(message)

func _register(id: int, identity: String, look := {}) -> void:
	appearances[id] = LOOK.normalize(avatar if id==1 else look)
	keys[id] = identity
	profiles[id] = store.get_profile(identity)
	ready_peers[id] = false

func _departed(id: int) -> void:
	if mode not in ["host","server"] or not keys.has(id):
		return
	if encounter and id in seats:
		if encounter.winner < 0:
			_forfeit(encounter,seats,id)
		_dismiss_duel(id)
	expeditions.erase(id)
	appearances.erase(id)
	field_exit.emit(id)
	keys.erase(id)
	profiles.erase(id)
	last_sent.erase(id)
	ready_peers.erase(id)
	for other in ready_peers:
		ready_peers[other] = false
	_publish.call_deferred()

func command(action: String, value := "") -> void:
	var match_id := str(battle.get("id",""))
	var round_id := int(battle.get("turn",0))
	if mode == "client":
		if peer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			request.rpc_id(1, action, value, match_id, round_id)
	elif mode != "server":
		_handle(1, action, value, match_id, round_id)

@rpc("any_peer","call_remote","reliable")
func request(action: String, value: String, match_id: String, round_id: int) -> void:
	if mode in ["host","server"] and value.length() <= 64:
		_handle(multiplayer.get_remote_sender_id(), action, value, match_id, round_id)

func _handle(id: int, action: String, value: String, match_id: String, round_id: int) -> void:
	if not profiles.has(id):
		return
	var keeper: Dictionary = profiles[id]
	var game = expeditions.get(id,encounter)
	var party: Array = [id,-1] if expeditions.has(id) else seats
	if game:
		if match_id != game.id or id not in party:
			return
		var side := party.find(id)
		match action:
			"done":
				if game.winner < 0:
					return
				if game.kind == "wild":
					expeditions.erase(id)
				else:
					_dismiss_duel(id)
			"flee":
				if game.winner < 0:
					_forfeit(game,party,id)
			_:
				if not game.submit(side, round_id, action, value):
					return
				if game.kind == "wild":
					game.ai_order(1)
				if game.orders.size() == 2:
					_settle_turn(game,party)
	else:
		match action:
			"train","add","lead","remove":
				if ready_peers[id]:
					return
				var ok: bool = store.train(keeper, value) if action == "train" else store.edit_team(keeper, value, action)
				if not ok:
					return
				_save(id)
			"wild":
				if ready_peers[id]:
					return
				var target := value
				if target.is_empty():
					var candidates := Dex.order.filter(func(p): return not keeper.pets.has(p))
					target = Dex.order.pick_random() if candidates.is_empty() else candidates.pick_random()
				elif not Dex.species.has(target):
					return
				var level := int(keeper.pets[keeper.team[0]])
				expeditions[id] = BATTLE.new("wild",[keeper,{"team":[target],"pets":{target:maxi(1,level)}}])
			"ready":
				if mode not in ["host","server"]:
					return
				ready_peers[id] = not ready_peers[id]
				if keys.size() == 2 and false not in ready_peers.values():
					seats = keys.keys()
					encounter = BATTLE.new("duel",[profiles[seats[0]],profiles[seats[1]]])
					countdown = 45.0
					for p in seats:
						ready_peers[p] = false
			_:
				return
	_publish()

func _save(id: int) -> void:
	if not store.save(keys[id], profiles[id]):
		push_error("无法写入训练师档案")
		if id == 1:
			notice.emit("档案写入失败，请检查存储空间。")
		else:
			notify_peer.rpc_id(id,"服务器档案写入失败，请联系房主。")

@rpc("authority","call_remote","reliable")
func notify_peer(message: String) -> void:
	notice.emit(message)

func _dismiss_duel(id: int) -> void:
	seats[seats.find(id)] = -2
	if not seats.any(func(p): return keys.has(p)):
		seats.clear()
		encounter = null

func _forfeit(game, party: Array, id: int) -> void:
	game.events = [{"type":"flee","text":"一方已撤离，战斗结束。"}]
	game.winner = 1 - party.find(id)
	_reward(game,party)

func _settle_turn(game, party: Array) -> void:
	game.resolve()
	if game.kind == "duel":
		countdown = 45.0
	if game.winner >= 0:
		_reward(game,party)

func _reward(game, party: Array) -> void:
	var id: int = party[game.winner]
	if profiles.has(id):
		var keeper: Dictionary = profiles[id]
		keeper.food += 3
		if game.caught != "" and not keeper.pets.has(game.caught):
			var captured: Dictionary = game.active(1)
			keeper.pets[game.caught] = captured.level
			if keeper.team.size() < 3:
				keeper.team.append(game.caught)
		_save(id)

func _process(delta: float) -> void:
	if not encounter or encounter.kind != "duel" or encounter.winner >= 0:
		return
	countdown -= delta
	if countdown <= 0:
		for side in 2:
			if not encounter.orders.has(side):
				encounter.submit(side, encounter.turn, "skill","strike")
		_settle_turn(encounter,seats)
		_publish()

func _publish() -> void:
	for id in keys:
		if id != 1:
			if id not in multiplayer.get_peers() or peer.get_peer(id).get_state() != ENetPacketPeer.STATE_CONNECTED:
				continue
		var state := {}
		if expeditions.has(id):
			state = expeditions[id].view(0)
		elif encounter and id in seats:
			state = encounter.view(seats.find(id))
		var room := {"count":keys.size(),"ready":ready_peers[id],"readies":ready_peers.values().count(true),
			"travelers":appearances.duplicate(true),"busy":encounter != null}
		var payload := [profiles[id],state,room]
		if last_sent.get(id) == payload:
			continue
		last_sent[id] = payload.duplicate(true)
		if not state.is_empty():
			var trainers := []
			for seat in ([id,-1] if state.kind=="wild" else seats):
				trainers.append(appearances.get(seat,{}))
			state["trainers"] = trainers
			state["seconds"] = ceili(countdown) if state.kind == "duel" else 0
		if id == 1:
			_apply(profiles[id].duplicate(true),state,room)
		else:
			snapshot.rpc_id(id,profiles[id],state,room)

@rpc("authority","call_remote","reliable")
func snapshot(keeper: Dictionary, state: Dictionary, room: Dictionary) -> void:
	_apply(keeper,state,room)

func _apply(keeper: Dictionary, state: Dictionary, room: Dictionary) -> void:
	profile = keeper
	battle = state
	lobby = room
	status = ""
	changed.emit()

func dress(raw: Dictionary) -> bool:
	var look := LOOK.normalize(raw)
	var file := FileAccess.open(avatar_file+".tmp",FileAccess.WRITE)
	if not file:
		return false
	file.store_string(JSON.stringify(look))
	file.close()
	if DirAccess.rename_absolute(avatar_file+".tmp",avatar_file)!=OK:
		return false
	avatar = look
	if mode=="client":
		if status.is_empty() and peer:
			send_look.rpc_id(1,look)
	else:
		appearances[1] = look
		_publish()
	return true

@rpc("any_peer","call_remote","reliable")
func send_look(raw: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode in ["server","host"] and keys.has(id):
		appearances[id] = LOOK.normalize(raw)
		_publish()

func field_pose(pos: Vector3, heading: float) -> void:
	if mode=="client" and status.is_empty():
		submit_pose.rpc_id(1,pos,heading)
	elif mode=="host":
		_relay_pose(1,pos,heading)

@rpc("any_peer","call_remote","unreliable_ordered",1)
func submit_pose(pos: Vector3, heading: float) -> void:
	if mode in ["server","host"]:
		_relay_pose(multiplayer.get_remote_sender_id(),pos,heading)

func _relay_pose(id: int,pos: Vector3,heading: float) -> void:
	if not keys.has(id) or not pos.is_finite() or not is_finite(heading) or pos.length()>80 or expeditions.has(id) or id in seats:
		return
	for other in keys:
		if other==id:
			continue
		if other==1:
			field_update.emit(id,pos,heading)
		elif other in multiplayer.get_peers():
			receive_pose.rpc_id(other,id,pos,heading)

@rpc("authority","call_remote","unreliable_ordered",1)
func receive_pose(id: int,pos: Vector3,heading: float) -> void:
	field_update.emit(id,pos,heading)

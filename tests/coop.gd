extends SceneTree

# Два независимых участника в одном процессе. Проверяем сеть без графики и звука.
# godot --headless -s tests/coop.gd
const Net = preload("res://net.gd")

class Replica:
	var authority := true
	var worlds: Array = []

	func load_world(value: int, _specs: Array) -> void:
		worlds.append(value)

func _initialize() -> void:
	call_deferred("_run")

func _participant(label: String) -> Net:
	var branch := Node.new()
	branch.name = label
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var net := Net.new()
	net.name = "Net"
	branch.add_child(net)
	return net

func _wait_for(net: Net, state: int) -> bool:
	var until := Time.get_ticks_msec() + 5000
	while net.state != state:
		if Time.get_ticks_msec() >= until:
			push_error("Таймаут сети, %s ждёт состояние %d, получено %d" % [net.get_path(), state, net.state])
			return false
		await process_frame
	return true

var builds := 0

func _map_view() -> Dictionary:
	builds += 1
	return {"war_clock": 60}

func _run() -> void:
	var host := _participant("Host")
	var client := _participant("Client")
	var replica := Replica.new()
	client.sim = {"targets": replica}
	host.push_campaign(_map_view)
	assert(builds == 0)
	if not host.host_game(0):
		quit(1)
		return
	var port := (host.multiplayer.multiplayer_peer as ENetMultiplayerPeer).host.get_local_port()
	for i in 2:
		host.push_campaign(_map_view)
		assert(builds == i)
		client.join_game("127.0.0.1", port)
		if not await _wait_for(host, Net.State.IN_GAME):
			quit(1)
			return
		for frame in 3:
			await process_frame
		assert(client.state == Net.State.CONNECTING)
		assert(not host._compact and host._snapshots.world == 0)
		host.world_info = JSON.stringify({"seed": 42 + i, "specs": []})
		host.resend_world()
		if not await _wait_for(client, Net.State.IN_GAME):
			quit(1)
			return
		assert(replica.worlds.back() == 42 + i and not replica.authority)
		client.push_campaign(_map_view)
		host.push_campaign(_map_view)
		assert(builds == i + 1)
		var deadline := Time.get_ticks_msec() + 3000
		while client.campaign_view.get("war_clock") != 60 or not host._compact:
			if Time.get_ticks_msec() >= deadline:
				push_error("Не завершился обмен картой и форматом снимков")
				quit(1)
				return
			await process_frame
		if i == 0:
			host.world_info = ""
			client.leave()
			if not await _wait_for(host, Net.State.HOSTING):
				quit(1)
				return
	# Серия тактов не собирает словарь заново. Явное действие не ждёт таймера.
	host.push_campaign(_map_view)
	var before := builds
	for frame in 120:
		host.push_campaign(_map_view, false)
	assert(builds == before and host._pending_map.is_valid())
	host.push_campaign(_map_view)
	assert(builds == before + 1 and not host._pending_map.is_valid())
	host.push_campaign(_map_view, false)
	host._next_map = Time.get_ticks_msec()
	host._process(0.0)
	assert(builds == before + 2 and not host._pending_map.is_valid())
	host.leave()
	if not await _wait_for(client, Net.State.OFF) or not host.is_solo() or not client.is_solo():
		quit(1)
		return
	assert(replica.authority and client.campaign_view.is_empty())
	print("COOP_OK")
	quit()

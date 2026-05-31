# scenes/game/Game.gd
extends Node2D

const PLAYER_SCENE = preload("uid://co881ot061i2m")#preload("res://scenes/game/Player.tscn")


# Точки спавна для каждого слота (до 8 игроков)
const SPAWN_POINTS: Array[Vector2] = [
	Vector2(100, 300),
	Vector2(300, 300),
	Vector2(500, 300),
	Vector2(700, 300),
	Vector2(200, 500),
	Vector2(400, 500),
	Vector2(600, 500),
	Vector2(800, 500),
]

@onready var _players_root: Node2D = $Players


func _ready() -> void:
	# Только хост спавнит игроков — клиенты получат их автоматически
	# через MultiplayerSpawner
	if not multiplayer.is_server():
		return

	var slot: int = 0
	for member in SteamManager.lobby_members:
		_spawn_player(member["steam_id"], member["steam_name"], slot)
		slot += 1


func _spawn_player(steam_id: int, steam_name: String, slot: int) -> void:
	var player: CharacterBody2D = PLAYER_SCENE.instantiate()

	# Уникальное имя узла = Peer ID Godot (требование MultiplayerSpawner)
	# Peer ID хоста = 1, остальные назначаются автоматически
	# Маппинг Steam ID → Peer ID через EOS/Steam API
	var peer_id: int = _get_peer_id_for_steam_id(steam_id)
	player.name = str(peer_id)

	# Задаём данные игрока ДО добавления в дерево
	player.player_steam_id = steam_id
	player.player_name     = steam_name
	player.position        = SPAWN_POINTS[slot % SPAWN_POINTS.size()]

	_players_root.add_child(player, true)  # true = синхронизировать имя узла

	# Назначаем authority: этот Peer контролирует своего персонажа
	# Только хост может вызывать set_multiplayer_authority
	player.set_multiplayer_authority(peer_id)

	# Передаём имя игрока всем клиентам через RPC
	_sync_player_name.rpc(peer_id, steam_name)


# Передаём имя всем — MultiplayerSynchronizer реплицирует position,
# но строки удобнее передать разово через RPC
@rpc("authority", "call_remote", "reliable")
func _sync_player_name(peer_id: int, name_str: String) -> void:
	var player_node = _players_root.get_node_or_null(str(peer_id))
	if player_node:
		player_node.player_name = name_str


# Маппинг Steam ID → Godot Peer ID
# SteamMultiplayerPeer назначает Peer ID на основе Steam ID
func _get_peer_id_for_steam_id(steam_id: int) -> int:
	if steam_id == SteamManager.steam_id:
		return multiplayer.get_unique_id()
	# SteamMultiplayerPeer предоставляет этот маппинг
	var peer := multiplayer.multiplayer_peer as SteamMultiplayerPeer
	if peer:
		return peer.get_peer_id_from_steam64(steam_id)
	return 1  # fallback — только для соло-теста

# autoload/SteamManager.gd
# Глобальный синглтон. Добавить в Project → AutoLoad с именем "SteamManager"
extends Node

# ── Константы ───────────────────────────────────────────────
const APP_ID: int = 480  # Тестовый ID Valve. Замени на свой при релизе.
# ── Публичные данные ─────────────────────────────────────────
var steam_id: int = 0
var steam_username: String = ""
var lobby_id: int = 0
var lobby_members: Array = []       # Array[{steam_id, steam_name, ready}]
var lobby_members_max: int = 8

# ── Сигналы для подписки из сцен ────────────────────────────
signal lobby_created_ok(lobby_id: int)
signal lobby_joined_ok(lobby_id: int)
signal lobby_join_failed(reason: String)
signal lobby_members_updated()
signal lobby_chat_received(sender_name: String, message: String, is_system: bool)
signal lobby_match_list_received(lobbies: Array)
signal lobby_left()
signal game_started()

# ────────────────────────────────────────────────────────────
func _ready() -> void:
	OS.set_environment("SteamAppId", str(APP_ID))
	OS.set_environment("SteamGameId", str(APP_ID))

	var result: Dictionary = Steam.steamInitEx()
	if result["status"] != Steam.STEAM_API_INIT_RESULT_OK:
		push_error("Steam не инициализирован: %s" % result)
		get_tree().quit()
		return

	steam_id       = Steam.getSteamID()
	steam_username = Steam.getPersonaName()

	# Подключаем все сигналы Steam
	Steam.lobby_created.connect(_on_steam_lobby_created)
	Steam.lobby_joined.connect(_on_steam_lobby_joined)
	Steam.lobby_chat_update.connect(_on_steam_lobby_chat_update)
	Steam.lobby_match_list.connect(_on_steam_lobby_match_list)
	Steam.lobby_message.connect(_on_steam_lobby_message)
	Steam.lobby_data_update.connect(_on_steam_lobby_data_update)
	Steam.join_requested.connect(_on_steam_join_requested)
	Steam.persona_state_change.connect(_on_persona_state_change)

	check_command_line()
	print("SteamManager: Готов. Пользователь: %s [%s]" % [steam_username, steam_id])


func _process(_delta: float) -> void:
	# ОБЯЗАТЕЛЬНО — без этого никакие колбэки Steam не сработают
	Steam.run_callbacks()


# ════════════════════════════════════════════════════════════
#  СОЗДАНИЕ ЛОББИ
# ════════════════════════════════════════════════════════════
func create_lobby(lobby_name: String, visibility: int, max_players: int) -> void:
	if lobby_id != 0:
		push_warning("Уже в лобби %s" % lobby_id)
		return
	lobby_members_max = max_players
	# Передаём видимость и макс. число игроков
	Steam.createLobby(visibility, max_players)
	# lobby_name сохраним в колбэке, когда получим lobby_id
	# Временно храним до колбэка
	_pending_lobby_name = lobby_name

var _pending_lobby_name: String = ""


func _on_steam_lobby_created(connect: int, new_lobby_id: int) -> void:
	if connect != 1:
		push_error("Не удалось создать лобби")
		return

	lobby_id = new_lobby_id
	Steam.setLobbyJoinable(lobby_id, true)

	var name_to_set := _pending_lobby_name if _pending_lobby_name != "" \
					   else steam_username
	Steam.setLobbyData(lobby_id, "name", name_to_set)
	Steam.setLobbyData(lobby_id, "max_players", str(lobby_members_max))
	Steam.setLobbyData(lobby_id, "version", "1.0")
	Steam.allowP2PPacketRelay(true)

	# ✅ Хост создаёт peer ЗДЕСЬ — сразу при создании лобби
	var peer := SteamMultiplayerPeer.new()
	var err := peer.create_host(0)
	if err != OK:
		push_error("Не удалось создать хост peer: %s" % err)
		return
	multiplayer.multiplayer_peer = peer

	get_lobby_members()
	emit_signal("lobby_created_ok", lobby_id)


# ════════════════════════════════════════════════════════════
#  ПОИСК И ВХОД В ЛОББИ
# ════════════════════════════════════════════════════════════
func request_lobby_list(filter_name: String = "", filter_free_slots: int = 0) -> void:
	Steam.addRequestLobbyListDistanceFilter(Steam.LOBBY_DISTANCE_FILTER_WORLDWIDE)
	Steam.addRequestLobbyListStringFilter("version", "1.0",
			Steam.LOBBY_COMPARISON_EQUAL)   # только наша версия игры
	# Фильтр по свободным местам (0 = без фильтра)
	if filter_free_slots > 0:
		Steam.addRequestLobbyListFilterSlotsAvailable(filter_free_slots)
	# Поиск по названию — Steam ищет подстроку в ключе "name"
	if filter_name.strip_edges() != "":
		Steam.addRequestLobbyListStringFilter("name", filter_name.strip_edges(),
				Steam.LOBBY_COMPARISON_EQUAL)
	Steam.requestLobbyList()


func _on_steam_lobby_match_list(lobbies: Array) -> void:
	emit_signal("lobby_match_list_received", lobbies)


func join_lobby(target_lobby_id: int) -> void:
	lobby_members.clear()
	Steam.joinLobby(target_lobby_id)


func _on_steam_lobby_joined(joined_lobby_id: int, _perm: int, _locked: bool, response: int) -> void:
	if response == Steam.CHAT_ROOM_ENTER_RESPONSE_SUCCESS:
		lobby_id = joined_lobby_id
		get_lobby_members()

		# ✅ Клиент создаёт peer ЗДЕСЬ — при входе в лобби
		var peer := SteamMultiplayerPeer.new()
		var host_steam_id: int = Steam.getLobbyOwner(lobby_id)
		var err := peer.create_client(host_steam_id, 0)
		if err != OK:
			push_error("Не удалось создать клиент peer: %s" % err)
			return
		multiplayer.multiplayer_peer = peer

		emit_signal("lobby_joined_ok", lobby_id)
	else:
		emit_signal("lobby_join_failed", _chat_response_to_string(response))


# ════════════════════════════════════════════════════════════
#  УЧАСТНИКИ ЛОББИ
# ════════════════════════════════════════════════════════════
func get_lobby_members() -> void:
	lobby_members.clear()
	var count: int = Steam.getNumLobbyMembers(lobby_id)
	for i in range(count):
		var member_id: int   = Steam.getLobbyMemberByIndex(lobby_id, i)
		var member_name: String = Steam.getFriendPersonaName(member_id)
		# Читаем готовность из метаданных члена лобби
		var ready_str: String = Steam.getLobbyMemberData(lobby_id, member_id, "ready")
		lobby_members.append({
			"steam_id":   member_id,
			"steam_name": member_name,
			"ready":      ready_str == "1",
			"is_host":    member_id == Steam.getLobbyOwner(lobby_id)
		})
	emit_signal("lobby_members_updated")


func set_my_ready(is_ready: bool) -> void:
	# Метаданные члена лобби видны всем участникам
	Steam.setLobbyMemberData(lobby_id, "ready", "1" if is_ready else "0")
	# Steam не всегда шлёт колбэк сразу — обновляем локально
	get_lobby_members()


func is_host() -> bool:
	return steam_id == Steam.getLobbyOwner(lobby_id)


func all_players_ready() -> bool:
	if lobby_members.size() < 2:
		# Хост один — только для теста
		return lobby_members.size() >= 1
	for member in lobby_members:
		if not member["ready"]:
			return false
	return true


# ════════════════════════════════════════════════════════════
#  ЧАТ
# ════════════════════════════════════════════════════════════
func send_chat_message(text: String) -> void:
	if lobby_id == 0 or text.strip_edges() == "":
		return
	Steam.sendLobbyChatMsg(lobby_id, text.strip_edges())


func _on_steam_lobby_message(lobby: int, user_id: int, message: String, _type: int) -> void:
	var sender: String = Steam.getFriendPersonaName(user_id)
	emit_signal("lobby_chat_received", sender, message, false)


# ════════════════════════════════════════════════════════════
#  СИСТЕМНЫЕ СОБЫТИЯ ЧАТА (вход/выход игроков)
# ════════════════════════════════════════════════════════════
func _on_steam_lobby_chat_update(lobby: int, change_id: int,
		_making_change_id: int, chat_state: int) -> void:
	var changer: String = Steam.getFriendPersonaName(change_id)
	var sys_msg: String = ""
	match chat_state:
		Steam.CHAT_MEMBER_STATE_CHANGE_ENTERED:
			sys_msg = "→ %s присоединился к лобби" % changer
		Steam.CHAT_MEMBER_STATE_CHANGE_LEFT:
			sys_msg = "← %s покинул лобби" % changer
		Steam.CHAT_MEMBER_STATE_CHANGE_KICKED:
			sys_msg = "✖ %s исключён из лобби" % changer
		Steam.CHAT_MEMBER_STATE_CHANGE_BANNED:
			sys_msg = "⛔ %s заблокирован" % changer
	if sys_msg != "":
		emit_signal("lobby_chat_received", "", sys_msg, true)
	get_lobby_members()


func _on_steam_lobby_data_update(updated_lobby: int, _member: int, _key: int) -> void:
	if updated_lobby != lobby_id:
		return
	get_lobby_members()
	# Клиент видит смену state → запускаем игру
	if not is_host():
		var state: String = Steam.getLobbyData(lobby_id, "state")
		if state == "in_game":
			emit_signal("game_started")


func _on_persona_state_change(user_id: int, _flag: int) -> void:
	if lobby_id > 0:
		get_lobby_members()


# ════════════════════════════════════════════════════════════
#  СТАРТ ИГРЫ (только хост)
# ════════════════════════════════════════════════════════════
func start_game() -> void:
	if not is_host():
		return
	Steam.setLobbyJoinable(lobby_id, false)
	# Записываем state — клиенты получат колбэк lobby_data_update
	Steam.setLobbyData(lobby_id, "state", "in_game")
	emit_signal("game_started")


@rpc("authority", "call_local", "reliable")
func _notify_clients_game_start() -> void:
	emit_signal("game_started")


# ════════════════════════════════════════════════════════════
#  ПОКИНУТЬ ЛОББИ
# ════════════════════════════════════════════════════════════
func leave_lobby() -> void:
	if lobby_id == 0:
		return
	Steam.leaveLobby(lobby_id)
	for member in lobby_members:
		if member["steam_id"] != steam_id:
			Steam.closeP2PSessionWithUser(member["steam_id"])
	lobby_id = 0
	lobby_members.clear()
	multiplayer.multiplayer_peer = null
	emit_signal("lobby_left")


# ════════════════════════════════════════════════════════════
#  ВСПОМОГАТЕЛЬНЫЕ
# ════════════════════════════════════════════════════════════
func check_command_line() -> void:
	var args: Array = OS.get_cmdline_args()
	if args.size() > 0 and args[0] == "+connect_lobby":
		if int(args[1]) > 0:
			join_lobby(int(args[1]))

# Обработчик приглашения в лобби через Steam Overlay (друг нажал "Пригласить")
func _on_steam_join_requested(lobby: int, _friend_id: int) -> void:
	join_lobby(lobby)
func _chat_response_to_string(r: int) -> String:
	match r:
		Steam.CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST: return "Лобби не существует"
		Steam.CHAT_ROOM_ENTER_RESPONSE_FULL:          return "Лобби заполнено"
		Steam.CHAT_ROOM_ENTER_RESPONSE_BANNED:        return "Вы забанены в этом лобби"
		Steam.CHAT_ROOM_ENTER_RESPONSE_LIMITED:       return "Аккаунт ограничен"
		_:                                             return "Неизвестная ошибка (%s)" % r

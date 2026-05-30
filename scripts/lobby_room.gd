extends Control
#LobbyRoom (Control)
#└── HBoxContainer
	#├── LEFT (VBoxContainer) — список + управление
	#│   ├── LobbyTitleLabel (Label)
	#│   ├── SettingsLabel (Label)    "Игроков: X/Y • Видимость: ..."
	#│   ├── PlayerList (VBoxContainer)
	#│   ├── ReadyBtn (Button)       "✅ Готов" / "❌ Не готов"
	#│   ├── StartBtn (Button)       "▶ Начать игру" (hidden для клиентов)
	#│   └── LeaveBtn (Button)       "← Выйти"
	#└── RIGHT (VBoxContainer) — чат
		#├── ChatLog (RichTextLabel)
		#├── ChatInput (LineEdit)
		#└── SendBtn (Button)        "➤ Отправить"
# scripts/LobbyRoom.gd


@onready var lobby_title: Label = %LobbyTitleLabel
@onready var settings_label: Label = %SettingsLabel
@onready var player_list: VBoxContainer = %PlayerList
@onready var ready_btn: Button = %ReadyBtn
@onready var start_btn: Button = %StartBtn
@onready var leave_btn: Button = %LeaveBtn
@onready var chat_log: RichTextLabel = %ChatLog
@onready var chat_input: LineEdit = %ChatInput
@onready var send_btn: Button = %SendBtn

# Сцена-шаблон элемента игрока LobbyPlayerEntry.tscn
const PLAYER_ENTRY_SCENE = preload("uid://cyuu2xgsvlbca")

var _my_ready: bool = false


func _ready() -> void:
	# Хосту сразу ставим готовность (он всегда готов)
	_my_ready = SteamManager.is_host()

	# Скрываем кнопку старта для клиентов
	start_btn.visible = SteamManager.is_host()
	start_btn.disabled = true

	# Подписываемся на сигналы менеджера
	SteamManager.lobby_members_updated.connect(_refresh_player_list)
	SteamManager.lobby_chat_received.connect(_on_chat_received)
	SteamManager.lobby_left.connect(_on_lobby_left)
	SteamManager.game_started.connect(_on_game_started)

	# Первичное обновление
	_refresh_player_list()
	_update_lobby_info()

	# Системное сообщение о входе
	_on_chat_received("", "→ Вы вошли в лобби", true)


# ─── Обновление UI списка игроков ───────────────────────────
func _refresh_player_list() -> void:
	# Очищаем старый список
	for child in player_list.get_children():
		child.queue_free()

	for member in SteamManager.lobby_members:
		var entry = PLAYER_ENTRY_SCENE.instantiate()
		player_list.add_child(entry)
		entry.setup(member)

	_update_start_btn()
	_update_ready_btn()


func _update_lobby_info() -> void:
	var name: String = Steam.getLobbyData(SteamManager.lobby_id, "name")
	lobby_title.text = name
	var max_p: int = SteamManager.lobby_members_max
	var cur: int   = SteamManager.lobby_members.size()
	settings_label.text = "Игроков: %d/%d" % [cur, max_p]


func _update_start_btn() -> void:
	if not SteamManager.is_host():
		return
	var all_ready: bool = SteamManager.all_players_ready()
	start_btn.disabled = not all_ready
	start_btn.tooltip_text = "" if all_ready else "Ожидание готовности всех игроков"


func _update_ready_btn() -> void:
	# Хост всегда "готов" — кнопка неактивна
	if SteamManager.is_host():
		ready_btn.text = "👑 Хост"
		ready_btn.disabled = true
		return
	ready_btn.text = "✅ Готов" if _my_ready else "⏳ Не готов"


# ─── Кнопки ─────────────────────────────────────────────────
func _on_ready_btn_pressed() -> void:
	_my_ready = not _my_ready
	SteamManager.set_my_ready(_my_ready)
	_update_ready_btn()


func _on_start_btn_pressed() -> void:
	if SteamManager.is_host() and SteamManager.all_players_ready():
		SteamManager.start_game()


func _on_leave_btn_pressed() -> void:
	SteamManager.leave_lobby()


# ─── Чат ────────────────────────────────────────────────────
func _on_send_btn_pressed() -> void:
	_send_message()


func _on_chat_input_submitted(_text: String) -> void:
	_send_message()


func _send_message() -> void:
	var text: String = chat_input.text.strip_edges()
	if text == "":
		return
	SteamManager.send_chat_message(text)
	chat_input.clear()


func _on_chat_received(sender_name: String, message: String, is_system: bool) -> void:
	if is_system:
		# Системное сообщение — серым курсивом
		chat_log.append_text("[color=gray][i]%s[/i][/color]\n" % message)
	else:
		# Обычное сообщение
		var color: String = "cyan" if sender_name == SteamManager.steam_username \
							else "white"
		chat_log.append_text("[b][color=%s]%s:[/color][/b] %s\n" \
							 % [color, sender_name, message])
	# Автоскролл вниз
	await get_tree().process_frame
	var scroll: VScrollBar = chat_log.get_v_scroll_bar()
	scroll.value = scroll.max_value


# ─── Переходы ────────────────────────────────────────────────
func _on_lobby_left() -> void:
	get_tree().call_deferred("change_scene_to_file", "uid://b21xqh3tj1x0a")#LobbyMenu.tscn



func _on_game_started() -> void:
	get_tree().call_deferred("change_scene_to_file", "uid://c6v5jppvx8yi2")#//scenes/game/Game.tscn

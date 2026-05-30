extends Control
#LobbyMenu (Control)
#└── MarginContainer
	#└── VBoxContainer
		#├── TabContainer
		#│   ├── CREATE (VBoxContainer)  ← вкладка создания
		#│   │   ├── LobbyNameEdit (LineEdit)
		#│   │   ├── VisibilityOption (OptionButton)
		#│   │   ├── MaxPlayersSlider (HSlider) + MaxPlayersLabel (Label)
		#│   │   └── CreateBtn (Button)  "Создать лобби"
		#│   └── SEARCH (VBoxContainer) ← вкладка поиска
		#│       ├── HBoxContainer
		#│       │   ├── SearchNameEdit (LineEdit)  "Поиск по названию..."
		#│       │   ├── FreeSlotsOption (OptionButton) "Мин. свободных мест"
		#│       │   └── SearchBtn (Button) "🔍 Найти"
		#│       └── LobbyList (ScrollContainer)
		#│           └── LobbyListVBox (VBoxContainer)
		#└── StatusLabel (Label)

# scripts/LobbyMenu.gd

@onready var lobby_name_edit: LineEdit = %LobbyNameEdit
@onready var visibility_option: OptionButton = %VisibilityOption
@onready var max_players_slider: HSlider = %MaxPlayersSlider
@onready var max_players_label: Label = %MaxPlayersLabel
@onready var search_name_edit: LineEdit = %SearchNameEdit
@onready var free_slots_option: OptionButton = %FreeSlotsOption
@onready var lobby_list_vbox: VBoxContainer = %LobbyListVBox
@onready var status_label: Label = %StatusLabel

# Маппинг: индекс OptionButton → LOBBY_TYPE_* enum Steam
const VISIBILITY_MAP: Array[int] = [
	2,  # PUBLIC
	1,  # FRIENDS_ONLY
	0,  # PRIVATE
]


func _ready() -> void:
	# Заполняем поля по умолчанию
	lobby_name_edit.text = "Лобби:  %s" % SteamManager.steam_username
	max_players_slider.min_value = 1.0  # 1 для тестирования
	max_players_slider.max_value = 8.0
	max_players_slider.value     = 4.0
	_on_max_players_slider_changed(4.0)

	visibility_option.add_item("Публичное")
	visibility_option.add_item("Только для друзей")
	visibility_option.add_item("Приватное")

	free_slots_option.add_item("Любое количество мест", 0)
	for i in range(1, 8):
		free_slots_option.add_item("Мин. %d свободных" % i, i)

	# Подписка на сигналы менеджера
	SteamManager.lobby_created_ok.connect(_on_lobby_created_ok)
	SteamManager.lobby_joined_ok.connect(_on_lobby_joined_ok)
	SteamManager.lobby_join_failed.connect(_on_lobby_join_failed)
	SteamManager.lobby_match_list_received.connect(_on_lobby_match_list)

	max_players_slider.value_changed.connect(_on_max_players_slider_changed)


func _on_max_players_slider_changed(value: float) -> void:
	max_players_label.text = "Игроков: %d" % int(value)


func _on_create_btn_pressed() -> void:
	var vis_index: int = visibility_option.get_selected_id()
	var lobby_type: int = VISIBILITY_MAP[vis_index]
	var max_p: int = int(max_players_slider.value)
	var name: String = lobby_name_edit.text.strip_edges()
	if name == "":
		name = SteamManager.steam_username

	status_label.text = "Создание лобби..."
	SteamManager.create_lobby(name, lobby_type, max_p)


func _on_search_btn_pressed() -> void:
	# Очищаем старый список
	for child in lobby_list_vbox.get_children():
		child.queue_free()
	status_label.text = "Поиск лобби..."

	var filter_name: String = search_name_edit.text.strip_edges()
	var free_slots: int = free_slots_option.get_selected_id()
	SteamManager.request_lobby_list(filter_name, free_slots)


func _on_lobby_match_list(lobbies: Array) -> void:
	for child in lobby_list_vbox.get_children():
		child.queue_free()

	if lobbies.is_empty():
		status_label.text = "Лобби не найдены"
		return

	status_label.text = "Найдено лобби: %d" % lobbies.size()
	for lobby in lobbies:
		var lname: String = Steam.getLobbyData(lobby, "name")
		var max_p_str: String = Steam.getLobbyData(lobby, "max_players")
		var cur_members: int  = Steam.getNumLobbyMembers(lobby)
		var max_p: int = int(max_p_str) if max_p_str != "" else 8
		var free_slots: int = max_p - cur_members

		var btn := Button.new()
		btn.text = "%-30s  [%d/%d]  Свободно: %d" % [lname, cur_members, max_p, free_slots]
		btn.pressed.connect(func(): SteamManager.join_lobby(lobby))
		lobby_list_vbox.add_child(btn)


func _on_lobby_created_ok(new_lobby_id: int) -> void:
	get_tree().call_deferred("change_scene_to_file", "uid://bjiycw7pi8pph")#LobbyRoom.tscn



func _on_lobby_joined_ok(joined_lobby_id: int) -> void:
	get_tree().call_deferred("change_scene_to_file", "uid://bjiycw7pi8pph")


func _on_lobby_join_failed(reason: String) -> void:
	status_label.text = "Ошибка входа: %s" % reason

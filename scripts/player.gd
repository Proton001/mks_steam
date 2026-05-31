# scenes/game/Player.gd
extends CharacterBody2D

const SPEED: float = 300.0

# Имя задаётся хостом после спавна через set_player_name RPC
@export var player_steam_id: int = 0
@export var player_name: String = "":
	set(value):
		player_name = value
		# Обновляем лейбл сразу при установке свойства
		if is_node_ready():
			_name_label.text = value

@onready var _name_label: Label    = $NameLabel
@onready var _camera:     Camera2D = $Camera2D


func _ready() -> void:
	_name_label.text = player_name

	# Камера активна только для локального игрока
	# multiplayer.get_unique_id() — наш Peer ID в сети Godot
	# set_multiplayer_authority() вызывается из Game.gd после спавна
	var is_mine: bool = is_multiplayer_authority()
	_camera.enabled = is_mine

	if not is_mine:
		# Чужой персонаж — отключаем обработку ввода
		set_physics_process(false)

	# Позиционируем лейбл над головой
	#_name_label.position = Vector2(-40, -60)


func _physics_process(_delta: float) -> void:
	# Только authority (владелец) обрабатывает ввод
	var direction := Vector2(
		Input.get_axis("ui_left",  "ui_right"),
		Input.get_axis("ui_up",    "ui_down")
	).normalized()

	velocity = direction * SPEED
	move_and_slide()

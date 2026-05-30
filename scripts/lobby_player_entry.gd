extends HBoxContainer

#LobbyPlayerEntry (HBoxContainer)
#├── AvatarRect (TextureRect)   64x64
#├── VBox (VBoxContainer)
#│   ├── PlayerName (Label)
#│   └── HostBadge (Label)  "👑 Хост"
#└── ReadyLabel (Label)         "✅ Готов" / "⏳ Не готов"


@onready var player_name: Label = %PlayerName
@onready var host_badge: Label = %HostBadge
@onready var ready_label: Label = %ReadyLabel

func setup(member: Dictionary) -> void:
	player_name.text = member["steam_name"]
	host_badge.visible = member.get("is_host", false)

	if member.get("ready", false):
		ready_label.text = "✅ Готов"
		ready_label.modulate = Color.GREEN
	else:
		ready_label.text = "⏳ Ждёт"
		ready_label.modulate = Color.YELLOW

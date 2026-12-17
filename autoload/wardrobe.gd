extends Node
## Autoload singleton "Wardrobe": your own coins, the hats and colours you
## bought with them, and what you're wearing.
##
## Unlike Progress (the crew's bank, kept on the host's save), this is yours:
## saved on your own computer in user://wardrobe.json, and it comes with you
## into any game you join. You earn coins whenever your crew reaches a finish
## (see ShopCatalog.coins_for_run and Level), and spend them in the garage's
## wardrobe (see ShopScreen). What you wear is shown to everyone through your
## player's `outfit` (see Player).

## Coins, owned things or what you wear changed.
signal changed

const SAVE_PATH := "user://wardrobe.json"

var coins := 0
## Hat ids and colour ids you own (the free ones aren't listed).
var hats: Array[String] = []
var colors: Array[String] = []
## What you wear: ShopCatalog.HATS / COLORS ids ("" = none / your own colour).
var hat := ""
var color := ""


func _ready() -> void:
	if "--reset-progress" in OS.get_cmdline_user_args():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	load_save()


func owns(kind: String, id: String) -> bool:
	if ShopCatalog.cosmetic_price(kind, id) == 0:
		return (ShopCatalog.HATS if kind == "hat" else ShopCatalog.COLORS).has(id)
	return id in (hats if kind == "hat" else colors)


func is_worn(kind: String, id: String) -> bool:
	return (hat if kind == "hat" else color) == id


## Buy a hat or colour with your coins, and put it on. False if you can't afford it.
func buy(kind: String, id: String) -> bool:
	if owns(kind, id):
		return wear(kind, id)
	var price := ShopCatalog.cosmetic_price(kind, id)
	if price <= 0 or coins < price:
		return false
	coins -= price
	(hats if kind == "hat" else colors).append(id)
	Sfx.play_ui("chime", -4.0)
	return wear(kind, id)


## Put on a hat or colour you own.
func wear(kind: String, id: String) -> bool:
	if not owns(kind, id):
		return false
	if kind == "hat":
		hat = id
	else:
		color = id
	save()
	changed.emit()
	return true


## The crew made it to a finish: here's your share.
func earn(amount: int) -> void:
	if amount <= 0:
		return
	coins += amount
	save()
	changed.emit()


## What you wear, as sent to everyone: "hat|color".
func outfit() -> String:
	return "%s|%s" % [hat, color]


func load_save() -> void:
	coins = 0
	hats = []
	colors = []
	hat = ""
	color = ""
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file:
		var data: Variant = JSON.parse_string(file.get_as_text())
		if data is Dictionary:
			coins = maxi(int(data.get("coins", 0)), 0)
			for id: Variant in data.get("hats", []):
				if ShopCatalog.HATS.has(str(id)) and str(id) != "":
					hats.append(str(id))
			for id: Variant in data.get("colors", []):
				if ShopCatalog.COLORS.has(str(id)) and str(id) != "":
					colors.append(str(id))
			hat = str(data.get("hat", ""))
			color = str(data.get("color", ""))
			if not owns("hat", hat):
				hat = ""
			if not owns("color", color):
				color = ""
	changed.emit()


func save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Could not save the wardrobe: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({coins = coins, hats = hats, colors = colors,
			hat = hat, color = color}, "  "))

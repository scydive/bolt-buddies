class_name ShopCatalog
## Everything the shops in the garage sell, besides vehicle parts (those are in
## Parts.PRICES).
##
##   ITEMS   Crew gear, bought with the crew's bank (see Progress): once bought,
##           every player has it, for good.
##   HATS    Cosmetics, bought with your own coins (see Wardrobe): yours alone,
##   COLORS  saved on your own computer, and you keep them whatever game you join.

## Crew gear: id -> name, price ($, from the crew's bank), and what it does.
const ITEMS := {
	"sneakers": {name = "Sneakers", price = 120,
			about = "Everyone runs a quarter faster on foot."},
	"spring_boots": {name = "Spring Boots", price = 150,
			about = "Everyone jumps half again as high."},
	"power_wrench": {name = "Power Wrench", price = 100,
			about = "The wrench fixes a dented part in half a second."},
	"strong_arm": {name = "Strong Arm", price = 140,
			about = "Lassos fly a lot further when you swing them all the way."},
	"long_grabber": {name = "Long Grabber", price = 180,
			about = "The grabber reaches loot up to 22 m away, and grabs again quicker."},
}

## Hats: id -> name and price (coins). "" is no hat.
const HATS := {
	"": {name = "No hat", price = 0},
	"cap": {name = "Cap", price = 40},
	"party": {name = "Party hat", price = 60},
	"beanie": {name = "Propeller beanie", price = 90},
	"top": {name = "Top hat", price = 120},
	"viking": {name = "Viking helmet", price = 160},
	"crown": {name = "Crown", price = 250},
}

## Body colours: id -> name, price (coins) and colour. "" is your own colour,
## picked from your player number. "rainbow" cycles through every colour.
const COLORS := {
	"": {name = "Your own colour", price = 0, color = Color.WHITE},
	"tomato": {name = "Tomato", price = 25, color = Color(0.92, 0.25, 0.2)},
	"tangerine": {name = "Tangerine", price = 25, color = Color(0.98, 0.55, 0.15)},
	"lemon": {name = "Lemon", price = 25, color = Color(0.98, 0.88, 0.25)},
	"mint": {name = "Mint", price = 25, color = Color(0.45, 0.92, 0.65)},
	"sky": {name = "Sky", price = 25, color = Color(0.4, 0.72, 0.98)},
	"grape": {name = "Grape", price = 25, color = Color(0.55, 0.3, 0.85)},
	"bubblegum": {name = "Bubblegum", price = 25, color = Color(0.98, 0.55, 0.78)},
	"snow": {name = "Snow", price = 40, color = Color(0.95, 0.95, 0.97)},
	"charcoal": {name = "Charcoal", price = 40, color = Color(0.2, 0.2, 0.23)},
	"gold": {name = "Gold", price = 200, color = Color(1.0, 0.78, 0.2)},
	"rainbow": {name = "Rainbow", price = 400, color = Color.WHITE},
}

## What each part that costs money does, for the part shop.
const PART_ABOUT := {
	Parts.Type.PANEL: "A thin plate: light walls, floors and fenders.",
	Parts.Type.BIG_WHEEL: "Rolls over rocks and logs that stop small wheels.",
	Parts.Type.TURBO: "A much stronger booster. Hold Shift.",
	Parts.Type.WINCH: "Reels in a rope tied to its drum: for heavy loot.",
	Parts.Type.HITCH: "Hooks up the trailer behind the vehicle.",
	Parts.Type.CORNER: "A sloped corner piece, to round off the front.",
	Parts.Type.CURVE: "A quarter-round block: smooth, rounded shapes.",
	Parts.Type.BEAM: "A long, thin bar: frames, bumpers and outriggers.",
}

## Coins each player earns for bringing the crew home: a bit for finishing,
## more for a bigger haul.
const COINS_FOR_FINISHING := 20
const COINS_PER_DOLLAR := 0.1


static func coins_for_run(banked: int) -> int:
	return COINS_FOR_FINISHING + int(banked * COINS_PER_DOLLAR)


static func item_price(id: String) -> int:
	return int(ITEMS[id].price) if ITEMS.has(id) else 0


## The price of a hat or a colour (kind is "hat" or "color").
static func cosmetic_price(kind: String, id: String) -> int:
	var list := HATS if kind == "hat" else COLORS
	return int(list[id].price) if list.has(id) else 0


static func cosmetic_name(kind: String, id: String) -> String:
	var list := HATS if kind == "hat" else COLORS
	return str(list[id].name) if list.has(id) else ""

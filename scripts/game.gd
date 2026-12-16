extends Node
## Global game state, autoloaded as `Game`: money and finances, the clock,
## guest feedback and rating, the lists of live entities, and the data tables
## (species, buildings, dig sites, guest thoughts, objectives).

signal message_posted(text: String, kind: String)
signal day_started(day: int)
signal selection_changed(obj: Object)
signal follow_requested(obj: Object)
## A message with buttons (see post_actions).
signal action_message_posted(msg: Dictionary)
## A building has been moved (BuildTool.move_building): it now stands at its
## new `origin` and `rot`. `from` and `from_rot` are where it stood.
signal building_moved(b: Building, from: Vector2i, from_rot: int)

const CELL := 2.0           # meters per grid cell
## Map sizes a new park can have, in cells per side (a cell is 2 m).
const MAP_SIZES: Array[int] = [128, 192, 256, 384]
const MAP_SIZE_NAMES: Array[String] = ["Small (256 m)", "Medium (384 m)", "Large (512 m)", "Huge (768 m)"]
const WATER_LEVEL := 0.0
## Game-seconds per in-game day. It was 240 until guests were found to run out
## of day before they reached the far side of a big park; everything counted
## per day (upkeep, wages, research and dig times, growth, breakdowns) was
## re-tuned with it so that a minute of play costs and yields what it did.
## Saves from the shorter day are converted on loading (SaveSystem._migrate_v2
## and `loaded_day_length`).
const DAY_LENGTH := 480.0
const OLD_DAY_LENGTH := 240.0

# --- Balance -----------------------------------------------------------------
const START_MONEY := 250000
const START_FEE := 300
## The ticket price guests consider fair for an average visit. How many guests
## turn up is scaled from this. What a visit felt worth is too (`felt_worth`).
## The price a guest already chose to pay is not itself a mark on the rating
## (`ticket_value`). Matt, 2026-12-16.
const FEE_ANCHOR := float(START_FEE)
## Children and seniors pay these shares of the ticket by default (Matt,
## 2026-12-11: discounts for both; the shares are ours). The player sets them
## in Park & Tickets (`child_ticket`, `senior_ticket`, one of
## CONCESSION_SHARES, saved).
const CHILD_TICKET := 0.5
const SENIOR_TICKET := 0.75
const CONCESSION_SHARES: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]
const COST_PATH := 15
const COST_TRACK := 30
const COST_ROAD := 25
const COST_FOOTBRIDGE := 120   # per cell of water crossed
const COST_ROAD_BRIDGE := 200
const COST_TRACK_BRIDGE := 160
const COST_FENCE := 60
const COST_TREE := 25
const COST_GIANT_TREE := 150
const COST_TERRAIN := 10
## The Grass tool lays fresh turf on a pasture patch (`Livestock.PATCH` cells
## square) that is grazed or trampled (Matt, 2026-12-13: it replaced the
## causeway; the price is ours).
const COST_GRASS := 20
const DINO_UPKEEP := 240       # per dinosaur per day
const HATCH_GENOME := 0.5      # genome needed before a species can be hatched
const INCUBATION := 30.0       # game-seconds for an egg
const GROW_DAYS := 1.0         # days for a hatchling to reach adult size
const LAB_TIME := 18.0         # game-seconds for one lab to process one fossil (x the species' rarity)
const ENTRANCE_MOVE_COST := 1000
## A park may have a second entrance (another Welcome Center) for this much.
## Guests come in through every open entrance (ParkSim): each brings its own
## stream of them.
const SECOND_ENTRANCE_COST := 200000
const SECOND_ENTRANCE_UPKEEP := 2000
## The two entrances' gates must be at least this many cells apart (60 m).
const ENTRANCE_GAP := 30
const MOVE_COST := 500
## Moving a building costs this share of its price, and never less than BUILDING_MOVE_LEAST.
const BUILDING_MOVE_SHARE := 0.25
const BUILDING_MOVE_LEAST := 250
const TREAT_COST := 200
## A ranger spaying or neutering a dinosaur (Matt, 2026-12-13: park dinosaurs
## breed unless they are): this share of its species' egg, rounded to $50
## (ours: $300 for an Edmontosaurus, $1,700 for a Tyrannosaurus).
const SPAY_SHARE := 0.05


func spay_cost(sp: String) -> int:
	return maxi(TREAT_COST, int(snappedf(float(SPECIES[sp]["cost"]) * SPAY_SHARE, 50.0)))
## Selling a dinosaur, grown or a hatchling waiting in the hatchery (Matt,
## 2026-12-13: "for 1/10th of their hatch price"): this share of its species'
## egg ($600 for an Edmontosaurus, $3,400 for a Tyrannosaurus).
const SALE_SHARE := 0.1


func sale_price(sp: String) -> int:
	return roundi(float(SPECIES[sp]["cost"]) * SALE_SHARE)
const REPAIR_COST := 30
const FIX_COST := 100          # a mechanic fixing a broken-down building
const CONTRACTOR_COST := 600   # paying an outside firm when you have no mechanics
const TRANQ_COST := 100
const DEATH_COMPENSATION := 5000
const SHOT_HP := 60.0          # what the helicopter's gun must do to a guest or a member of staff

## Food (2026-12-08): `"mass"` is an adult's weight in kg and `"food"` what it eats a day,
## in kg: meat for the hunters (a little under 1% of their weight for the giants, 4% for
## the small, active raptor, as for big predators today), fresh plants for the rest (about
## 1.5% to 3%, as for elephants and rhinos). `"meal"` is how many days of food a full
## stomach holds: hunters gorge and then go days without, herbivores feed all day.
## Hunger runs from 0 (full) to 1 (empty) over `meal` days (`Dinosaur.food_per_day`, `stomach`).
const SPECIES := {
	"edmontosaurus": {
		"name": "Edmontosaurus", "diet": "herbivore", "model": "hadrosaur",
		"cost": 6000, "wow": 1.0, "scale": 1.0, "bulk": 1.0, "rarity": 1.0, "fossils": 6,
		"color": Color(0.62, 0.52, 0.36), "color2": Color(0.85, 0.78, 0.6),
		"walk_speed": 2.2, "run_speed": 6.0,
		"mass": 4000, "food": 130, "meal": 0.75, "thirst_rate": 1.0 / 260.0,
		"health": 300.0, "attack": 0.0, "defense": 0.0,
		"space": 50, "social": Vector2i(2, 8), "forest": 0.125, "aggression": 0.1, "wade": 0.14,
		"desc": "A gentle duck-billed herd animal. Easy to keep, likes company and some tree cover.",
	},
	"deinonychus": {
		"name": "Deinonychus", "diet": "carnivore", "model": "raptor",
		"cost": 9000, "wow": 1.5, "scale": 0.42, "bulk": 0.5, "rarity": 1.3, "fossils": 10,
		"color": Color(0.4, 0.36, 0.3), "color2": Color(0.75, 0.3, 0.2),
		"walk_speed": 2.6, "run_speed": 9.0,
		"mass": 75, "food": 3, "meal": 4.0, "thirst_rate": 1.0 / 260.0,
		"health": 90.0, "attack": 16.0, "defense": 0.0,
		"space": 35, "social": Vector2i(2, 6), "forest": 0.1, "aggression": 0.7,
		"desc": "A small, fast carnivore that hunts in packs. Unhappy alone, and quick to test the fences.",
	},
	"thescelosaurus": {
		"name": "Thescelosaurus", "diet": "herbivore", "model": "thescelosaur",
		"cost": 7000, "wow": 1.1, "scale": 1.0, "bulk": 0.6, "rarity": 0.8, "fossils": 4,
		"color": Color(0.45, 0.47, 0.3), "color2": Color(0.8, 0.72, 0.52),
		"walk_speed": 2.4, "run_speed": 8.0,
		"mass": 300, "food": 12, "meal": 0.75, "thirst_rate": 1.0 / 260.0,
		"health": 70.0, "attack": 0.0, "defense": 0.0,
		"space": 30, "social": Vector2i(3, 10), "forest": 0.2, "aggression": 0.1,
		"desc": "A small, quick herbivore that lives in groups and breeds fast. Its only defense is speed. A favorite meal of every carnivore.",
	},
	"deinosuchus": {
		"name": "Deinosuchus", "diet": "carnivore", "model": "crocodilian",
		"cost": 12000, "wow": 2.9, "scale": 1.0, "bulk": 1.5, "rarity": 1.6, "fossils": 12,
		"color": Color(0.33, 0.36, 0.25), "color2": Color(0.8, 0.76, 0.58),
		"walk_speed": 1.5, "run_speed": 5.0,
		"mass": 7000, "food": 40, "meal": 3.0, "thirst_rate": 1.0 / 220.0,
		"health": 460.0, "attack": 70.0, "defense": 8.0,
		"space": 110, "social": Vector2i(1, 3), "forest": 0.0, "aggression": 0.45, "shore": true, "aquatic": true, "ambush": true, "float": 1.7,
		"desc": "A giant alligator relative, 12 m long. It lies low in the water and lunges at prey that comes to the bank. It also catches fish. Needs at least 192 m² of enclosed water, and is happiest with 480 m².",
	},
	"stegosaurus": {
		"name": "Stegosaurus", "diet": "herbivore", "model": "stegosaur",
		"cost": 11000, "wow": 1.6, "scale": 1.0, "bulk": 1.1, "rarity": 1.2, "fossils": 8,
		"color": Color(0.42, 0.5, 0.38), "color2": Color(0.85, 0.5, 0.25),
		"walk_speed": 1.8, "run_speed": 4.5,
		"mass": 3500, "food": 110, "meal": 0.75, "thirst_rate": 1.0 / 270.0,
		"health": 360.0, "attack": 0.0, "defense": 20.0,
		"space": 55, "social": Vector2i(1, 6), "forest": 0.15, "aggression": 0.2,
		"desc": "A plated browser with a spiked tail. Slow, but dangerous to attack. Loves forest.",
	},
	"allosaurus": {
		"name": "Allosaurus", "diet": "carnivore", "model": "theropod",
		"cost": 18000, "wow": 2.5, "scale": 1.0, "bulk": 1.0, "rarity": 1.5, "fossils": 12,
		"color": Color(0.56, 0.4, 0.27), "color2": Color(0.82, 0.68, 0.48),
		"walk_speed": 2.5, "run_speed": 7.5,
		"mass": 1800, "food": 30, "meal": 2.0, "thirst_rate": 1.0 / 260.0,
		"health": 260.0, "attack": 45.0, "defense": 0.0,
		"space": 120, "social": Vector2i(1, 3), "forest": 0.06, "aggression": 0.6,
		"desc": "A big predator and a star attraction. Keep it fed, and keep the fences strong.",
	},
	"ankylosaurus": {
		"name": "Ankylosaurus", "diet": "herbivore", "model": "ankylosaur",
		"cost": 20000, "wow": 2.3, "scale": 1.0, "bulk": 1.3, "rarity": 1.5, "fossils": 12,
		"color": Color(0.62, 0.5, 0.33), "color2": Color(0.5, 0.3, 0.2),
		"walk_speed": 1.7, "run_speed": 4.2,
		"mass": 6000, "food": 160, "meal": 0.75, "thirst_rate": 1.0 / 260.0,
		"health": 440.0, "attack": 0.0, "defense": 34.0,
		"space": 60, "social": Vector2i(1, 4), "forest": 0.1, "aggression": 0.25,
		"desc": "A living tank with a bone club on its tail. No animal in the park is harder to bring down.",
	},
	"triceratops": {
		"name": "Triceratops", "diet": "herbivore", "model": "ceratopsian",
		"cost": 22000, "wow": 1.8, "scale": 1.0, "bulk": 1.2, "rarity": 1.0, "fossils": 8,
		"color": Color(0.5, 0.47, 0.4), "color2": Color(0.8, 0.62, 0.4),
		"walk_speed": 2.0, "run_speed": 5.5,
		"mass": 7000, "food": 190, "meal": 0.75, "thirst_rate": 1.0 / 260.0,
		"health": 420.0, "attack": 0.0, "defense": 28.0,
		"space": 60, "social": Vector2i(1, 5), "forest": 0.075, "aggression": 0.3,
		"desc": "A horned tank. Stands its ground and fights back against predators.",
	},
	"quetzalcoatlus": {
		"name": "Quetzalcoatlus", "diet": "carnivore", "model": "pterosaur",
		"cost": 24000, "wow": 3.0, "scale": 1.0, "bulk": 0.8, "rarity": 1.4, "fossils": 9,
		"color": Color(0.6, 0.6, 0.6), "color2": Color(0.55, 0.25, 0.22),
		"walk_speed": 2.2, "run_speed": 6.0,
		"mass": 250, "food": 11, "meal": 2.0, "thirst_rate": 1.0 / 240.0,
		"health": 160.0, "attack": 22.0, "defense": 4.0,
		"space": 90, "social": Vector2i(1, 4), "forest": 0.0, "aggression": 0.3, "shore": true, "fisher": true, "flies": true,
		"desc": "A giant pterosaur as tall as a giraffe, with a wingspan of 10 m. It stalks small animals on foot, takes carcasses and catches fish from the shore. With no meat in its exhibit it flies out to hunt wild goats and pigs and carries the kill home. Raised by hand and fitted with a tracking collar, it flies home to its exhibit's water. Keep fish in that water. A hungry one, or one caught in a storm, can stray, and rangers bring it back.",
	},
	"brachiosaurus": {
		"name": "Brachiosaurus", "diet": "herbivore", "model": "sauropod",
		"cost": 26000, "wow": 3.2, "scale": 1.0, "bulk": 2.2, "rarity": 1.8, "fossils": 14,
		"color": Color(0.5, 0.53, 0.5), "color2": Color(0.75, 0.74, 0.65),
		"walk_speed": 2.0, "run_speed": 3.5,
		"mass": 35000, "food": 500, "meal": 0.6, "thirst_rate": 1.0 / 240.0,
		"health": 900.0, "attack": 0.0, "defense": 18.0,
		"space": 130, "social": Vector2i(1, 4), "forest": 0.15, "aggression": 0.15, "security": 1, "wade": 0.12,
		"desc": "A towering giant and a huge draw. Needs lots of room, lots of food and high-security fences.",
	},
	"spinosaurus": {
		"name": "Spinosaurus", "diet": "carnivore", "model": "spinosaur",
		"cost": 30000, "wow": 3.8, "scale": 1.0, "bulk": 1.4, "rarity": 2.0, "fossils": 16,
		"color": Color(0.35, 0.41, 0.4), "color2": Color(0.86, 0.48, 0.2),
		"walk_speed": 2.2, "run_speed": 6.0,
		"mass": 7000, "food": 70, "meal": 2.0, "thirst_rate": 1.0 / 220.0,
		"health": 420.0, "attack": 60.0, "defense": 0.0,
		"space": 150, "social": Vector2i(1, 2), "forest": 0.025, "aggression": 0.5, "shore": true, "aquatic": true, "security": 1,
		"desc": "A sail-backed river giant, longer than any other carnivore. It swims and catches fish. Needs high-security fences and at least 192 m² of enclosed water, and is happiest with 480 m².",
	},
	"tyrannosaurus": {
		"name": "Tyrannosaurus", "diet": "carnivore", "model": "tyrannosaur",
		"cost": 34000, "wow": 4.2, "scale": 1.0, "bulk": 1.5, "rarity": 2.2, "fossils": 16,
		"color": Color(0.37, 0.31, 0.22), "color2": Color(0.72, 0.64, 0.48),
		"walk_speed": 2.6, "run_speed": 7.0,
		"mass": 7500, "food": 75, "meal": 2.0, "thirst_rate": 1.0 / 260.0,
		"health": 480.0, "attack": 80.0, "defense": 0.0,
		"space": 170, "social": Vector2i(1, 2), "forest": 0.05, "aggression": 0.8, "security": 1,
		"desc": "The park's greatest draw and its greatest danger. Needs a huge enclosure and high-security fences.",
	},
}

const BUILDINGS := {
	# The gate is the cell in front of the middle of the front (Building.front_cell).
	"entrance": {
		"name": "Welcome Center", "kind": "entrance", "cost": 0, "upkeep": 0,
		"size": Vector2i(5, 6), "color": Color(0.55, 0.42, 0.3), "desc": "Where guests arrive and leave.",
	},
	# The old 3 x 2 gatehouse, kept by saved parks with no room behind it for a
	# Welcome Center (BuildTool.grow_buildings); moving it builds a Welcome Center.
	"entrance_small": {
		"name": "Park Entrance", "kind": "entrance", "cost": 0, "upkeep": 0, "hidden": true,
		"size": Vector2i(3, 2), "color": Color(0.55, 0.42, 0.3), "desc": "Where guests arrive and leave.",
	},
	"food_stand": {
		"name": "Food Stand", "kind": "shop", "serves": "hunger", "price": 24,
		"cost": 2500, "upkeep": 300, "size": Vector2i(2, 2), "color": Color(0.85, 0.42, 0.2),
		"desc": "Feeds hungry guests and earns money. Must face a path.",
	},
	"restroom": {
		"name": "Restrooms", "kind": "shop", "serves": "bladder", "price": 0,
		"cost": 1500, "upkeep": 200, "size": Vector2i(2, 2), "color": Color(0.3, 0.52, 0.78),
		"desc": "Guests get unhappy without one. Must face a path.",
	},
	# Medical care (guests' emergencies: see Medical).
	"first_aid": {
		"name": "First Aid Clinic", "kind": "clinic", "serves": "first_aid", "salaries": 350,
		"cost": 4000, "upkeep": 200, "size": Vector2i(3, 2), "color": Color(0.2, 0.55, 0.38),
		"desc": "A paramedic in a buggy treats guests who fall ill or are hurt within about 180 m and brings serious cases here. Guests left without help think much worse of the park. Must face a path.",
	},
	"helipad": {
		"name": "Helipad", "kind": "helipad", "salaries": 400,
		"cost": 22000, "upkeep": 500, "size": Vector2i(4, 4), "color": Color(0.9, 0.55, 0.15),
		"desc": "The park's helicopter flies seriously ill or injured guests to your First Aid Clinic or the mainland from anywhere in the park. Its ranger darts loose dinosaurs from the air and it lifts them home. Only a helicopter can move a sleeping dinosaur. On its pad you can fly it yourself (select it, or walk up and press E) and do its work with E.",
	},
	# A range of items, each priced on its own (ShopItems; Matt, 2026-12-13).
	# Guests browse and not all of them buy. The items and figures are ours:
	# about twice real park prices, as the food and drink are.
	"souvenir_shop": {
		"name": "Souvenir Shop", "kind": "shop", "serves": "souvenir",
		"cost": 3500, "upkeep": 480, "size": Vector2i(2, 2), "color": Color(0.7, 0.35, 0.65),
		"desc": "Sells postcards, key chains, T-shirts, plush dinosaurs, field guides and fossil casts. Excited guests come in to look, and many buy. Must face a path.",
		"items": [
			{"id": "postcards", "name": "Postcards", "price": 8, "age": [0.3, 0.8, 1.3], "tourist": 0.3, "taste": {"nature": 0.4, "learner": 0.2}},
			{"id": "keychain", "name": "Key chain", "price": 18, "age": [0.9, 0.7, 0.3], "taste": {"thrill": 0.3}},
			{"id": "tshirt", "name": "T-shirt", "price": 55, "age": [0.5, 1.0, 0.4], "tourist": 0.2, "taste": {"thrill": 0.5}},
			{"id": "plush", "name": "Plush dinosaur", "price": 50, "age": [2.0, 0.3, 0.5], "taste": {"family": 0.8}},
			{"id": "guide", "name": "Field guide", "price": 40, "age": [0.3, 0.6, 1.0], "taste": {"learner": 0.9, "nature": 0.4}},
			{"id": "fossil", "name": "Fossil cast", "price": 100, "age": [0.3, 0.5, 0.6], "tourist": 0.3, "taste": {"learner": 0.5, "thrill": 0.4}},
		],
	},
	"drinks_stand": {
		"name": "Drinks Stand", "kind": "shop", "serves": "thirst", "price": 12,
		"cost": 1800, "upkeep": 180, "size": Vector2i(1, 1), "color": Color(0.3, 0.7, 0.85),
		"desc": "Sells cold drinks to thirsty guests. Must face a path.",
	},
	"restaurant": {
		"name": "Restaurant", "kind": "shop", "serves": "meal", "price": 60, "also": ["bladder"],
		"cost": 7000, "upkeep": 1200, "size": Vector2i(3, 2), "color": Color(0.75, 0.25, 0.22),
		"desc": "A sit-down meal that feeds guests, quenches thirst and rests tired feet. Any guest can use its restrooms. Must face a path.",
	},
	"picnic_area": {
		"name": "Picnic Area", "kind": "rest", "any_side": true, "serves": "rest", "price": 0,
		"cost": 800, "upkeep": 40, "size": Vector2i(2, 2), "color": Color(0.55, 0.38, 0.22),
		"desc": "Benches and tables where tired guests sit down for free. Must touch a path.",
	},
	# Decorations (Matt, 2026-12-10): `"scenery"` is the thought a guest who walks
	# past takes away, and each kind he sees adds to his visit (`SCENERY_GAIN`).
	# Those with `"tend"` are planted and need a landscaper (`Grounds.care`).
	"garden": {
		"name": "Fountain Garden", "kind": "decor", "scenery": "garden", "tend": true,
		"cost": 1200, "upkeep": 60, "size": Vector2i(2, 2), "color": Color(0.85, 0.4, 0.6),
		"desc": "Flowers and a fountain. Guests walking past enjoy the park a little more. Landscapers keep it tidy. Must face a path. The mouse wheel switches to the 9 x 9 Grand Garden.",
	},
	"grand_garden": {
		"name": "Grand Garden", "kind": "decor", "scenery": "garden", "tend": true, "walks": true, "also": ["rest"],
		"cost": 9000, "upkeep": 300, "size": Vector2i(9, 9), "color": Color(0.8, 0.5, 0.7),
		"desc": "A large formal garden. A footpath from each side leads to a loop around the fountain in the middle, and guests walk through it. Tired guests rest on its benches for free. Landscapers keep it tidy.",
	},
	"flower_garden": {
		"name": "Flower Garden", "kind": "decor", "any_side": true, "scenery": "garden", "tend": true,
		"cost": 2400, "upkeep": 100, "size": Vector2i(3, 3), "color": Color(0.9, 0.5, 0.3),
		"desc": "Formal flower beds around a sundial. Each kind of decoration a guest walks past adds a little to the visit. Landscapers keep it tidy. Must touch a path.",
	},
	"topiary": {
		"name": "Topiary Garden", "kind": "decor", "scenery": "garden", "tend": true,
		"cost": 1800, "upkeep": 80, "size": Vector2i(2, 2), "color": Color(0.3, 0.6, 0.3),
		"desc": "A hedge clipped into a long-necked dinosaur. Each kind of decoration a guest walks past adds a little to the visit. Landscapers keep it trimmed. Must face a path.",
	},
	"statue": {
		"name": "Bronze Statue", "kind": "decor", "scenery": "sculpture",
		"cost": 3000, "upkeep": 20, "size": Vector2i(2, 2), "color": Color(0.3, 0.45, 0.4),
		"desc": "A life-size bronze horned dinosaur on a limestone plinth. Each kind of decoration a guest walks past adds a little to the visit. Needs no care. Must face a path.",
	},
	"fossil_display": {
		"name": "Fossil Display", "kind": "decor", "scenery": "sculpture",
		"cost": 2200, "upkeep": 20, "size": Vector2i(2, 1), "color": Color(0.85, 0.75, 0.5),
		"desc": "A limestone slab with a fossil skeleton, under its own little roof. Each kind of decoration a guest walks past adds a little to the visit. Needs no care. Must face a path.",
	},
	# Out of the build menu (Matt, 2026-12-12: so Amenities fits in two rows). Parks that have one keep it.
	"egg_sculpture": {
		"name": "Egg Sculpture", "kind": "decor", "any_side": true, "scenery": "sculpture", "hidden": true,
		"cost": 900, "upkeep": 10, "size": Vector2i(1, 1), "color": Color(0.9, 0.87, 0.75),
		"desc": "Three giant stone eggs in a nest. Each kind of decoration a guest walks past adds a little to the visit. Needs no care. Must touch a path.",
	},
	"gazebo": {
		"name": "Gazebo", "kind": "rest", "any_side": true, "serves": "rest", "price": 0, "scenery": "gazebo",
		"cost": 1600, "upkeep": 50, "size": Vector2i(2, 2), "color": Color(0.5, 0.62, 0.5),
		"desc": "A timber pavilion with benches where tired guests sit down for free. It counts as a decoration too. Must touch a path.",
	},
	# Play areas (Matt, 2026-12-10): free, and parties with children make for
	# them. `"play"` is the thought a child who played there takes away
	# (`Visitor.played`, `PLAY_CHILD`, `PLAY_FAMILY`).
	"dig_pit": {
		"name": "Fossil Dig Pit", "kind": "play", "serves": "play", "price": 0, "play": "dig_pit",
		"cost": 1800, "upkeep": 60, "size": Vector2i(3, 3), "color": Color(0.88, 0.78, 0.55),
		"desc": "A sand pit where children dig up plaster bones. Free. Children who play here enjoy the visit more, and so do the adults with them. Must face a path.",
	},
	"playground": {
		"name": "Dinosaur Playground", "kind": "play", "serves": "play", "price": 0, "play": "playground",
		"cost": 3200, "upkeep": 90, "size": Vector2i(3, 3), "color": Color(0.45, 0.68, 0.4),
		"desc": "A long-necked dinosaur slide and a rib-cage climbing frame. Free. Children who play here enjoy the visit more, and so do the adults with them. Must face a path.",
	},
	"fossil_museum": {
		"name": "Fossil Museum", "kind": "attraction", "serves": "museum", "price": 30,
		"cost": 12000, "upkeep": 450, "size": Vector2i(3, 3), "color": Color(0.8, 0.72, 0.55),
		"desc": "Skeletons and exhibits. Adds excitement even in a park with few dinosaurs. Must face a path.",
	},
	"resort": {
		# $250 a night (Matt, 2026-12-11: hotels were too profitable at $500; the
		# figure is ours). Guests judge rooms against this fair price.
		"name": "Resort Hotel", "kind": "resort", "serves": "room", "price": 250, "rooms": 48,
		# Open to every guest, not just those staying: its restaurant, restrooms and lounge.
		"also": ["meal", "bladder", "rest"], "meal_price": 60,
		"cost": 90000, "upkeep": 6000, "salaries": 2000, "size": Vector2i(8, 6), "color": Color(0.35, 0.55, 0.7),
		"desc": "A grand hotel with 48 rooms around a pool. Parties pay per night, and happy guests stay several days. Any guest can eat, rest, use the restrooms and shelter from storms here. Must face a path.",
	},
	"viewing_platform": {
		"name": "Viewing Platform", "kind": "viewing",
		"cost": 1200, "upkeep": 80, "size": Vector2i(1, 1), "color": Color(0.6, 0.45, 0.3),
		"desc": "Guests on the path beside it enjoy dinosaurs twice as much. Must face a path.",
	},
	"viewing_tower": {
		"name": "Viewing Tower", "kind": "tower", "any_side": true, "serves": "view",
		"view": {"range": 70.0, "bonus": 2.5, "height": 10.15, "time": 15.0},
		"cost": 9000, "upkeep": 240, "size": Vector2i(3, 3), "color": Color(0.35, 0.55, 0.6),
		"desc": "Stairs up to a roofed deck 9 m high. Guests see dinosaurs up to 70 m away and enjoy them 2.5 times as much. Must touch a path.",
	},
	"viewing_dome": {
		"name": "Viewing Dome", "kind": "dome",
		"cost": 15000, "upkeep": 400, "size": Vector2i(3, 3), "color": Color(0.55, 0.7, 0.75),
		"desc": "A glass dome inside an enclosure, reached by tunnel from an entrance outside the fence. Place the entrance facing a path first, then the dome within 30 tiles. Guests see the animals face to face, three times as thrilling. The price includes the entrance.",
	},
	"dome_entrance": {
		"name": "Dome Entrance", "kind": "dome_entrance", "serves": "view",
		"view": {"range": 40.0, "bonus": 3.0, "height": 1.80, "time": 20.0},
		"cost": 2500, "upkeep": 80, "size": Vector2i(1, 2), "color": Color(0.55, 0.7, 0.75),
		"desc": "Stairs down to the tunnel that leads to the nearest Viewing Dome (within 30 tiles). Must face a path.",
	},
	"shelter": {
		"name": "Storm Shelter", "kind": "shelter",
		"cost": 1500, "upkeep": 60, "size": Vector2i(2, 2), "color": Color(0.35, 0.5, 0.4),
		"desc": "Keeps nearby guests happy during storms. Must face a path.",
	},
	"tour_station": {
		"name": "Safari Tour Station", "kind": "tour", "serves": "tour", "price": 50,
		"cost": 5000, "upkeep": 500, "size": Vector2i(2, 2), "color": Color(0.9, 0.7, 0.2),
		"desc": "Runs jeep tours along tour track, even through enclosures. Must face a path and touch tour track.",
	},
	"balloon_field": {
		"name": "Balloon Ride", "kind": "attraction", "serves": "view", "price": 60,
		# Seen from the balloon (Balloon.eye) while it is aloft; "balloon": basket places in parties, cruising height.
		"view": {"range": 95.0, "bonus": 2.5, "height": 28.0, "time": 60.0},
		"balloon": {"parties": 3, "altitude": 28.0},
		"cost": 14000, "upkeep": 220, "salaries": 500, "size": Vector2i(4, 4), "color": Color(0.8, 0.3, 0.2),
		"desc": "A hot air balloon lifts up to 3 parties 28 m up and drifts over the nearest dinosaurs. Guests see animals up to 95 m away, 2.5 times as thrilling. Ticket per person. Must face a path.",
	},
	"herbivore_feeder": {
		"name": "Herbivore Feeder", "kind": "feeder", "diet": "herbivore",
		"cost": 1500, "upkeep": 240, "size": Vector2i(1, 1), "color": Color(0.85, 0.75, 0.3),
		"desc": "Feeds herbivores in the same enclosure.",
	},
	"carnivore_feeder": {
		"name": "Livestock Feeder", "kind": "feeder", "diet": "carnivore",
		"cost": 2500, "upkeep": 500, "size": Vector2i(2, 2), "color": Color(0.5, 0.3, 0.25),
		"desc": "Switched on, it lets out a live goat or pig four times a day for hungry carnivores to hunt. A goat is 45 kg of meat, a pig 90. In an enclosure it pauses when there are enough. Uneaten animals form herds, graze, drink and breed, so switch it off when there are enough.",
	},
	"fossil_lab": {
		"name": "Fossil Lab", "kind": "lab",
		"cost": 15000, "upkeep": 800, "size": Vector2i(2, 2), "color": Color(0.75, 0.8, 0.85),
		"desc": "Turns fossils into genome progress and houses the head paleontologist's team, which runs the studies. More labs decode faster, and up to five speed up the studies.",
	},
	"hatchery": {
		"name": "Hatchery", "kind": "hatchery",
		"cost": 10000, "upkeep": 800, "size": Vector2i(2, 2), "color": Color(0.85, 0.85, 0.7),
		"desc": "Incubates dinosaur eggs, two at a time.",
	},
	"rd_workshop": {
		"name": "R&D Workshop", "kind": "rd", "unique": true,
		"cost": 18000, "upkeep": 800, "size": Vector2i(3, 2), "color": Color(0.2, 0.5, 0.62),
		"desc": "A second engineering team. Two park development projects run at once (Engineering window). One per park.",
	},
	# With a garage for its two jeeps (Matt, 2026-12-13, as the Maintenance
	# Workshop's): 5 x 3, the old 2 x 2 lodge and tower grown by the two bays.
	"ranger_station": {
		"name": "Ranger Station", "kind": "ranger", "salaries": 400,
		"cost": 6000, "upkeep": 300, "size": Vector2i(5, 3), "color": Color(0.3, 0.45, 0.3),
		"garage": {"bays": [Vector2(-2.985, 0.25), Vector2(-0.205, 0.25)], "door": 2.9, "width": 2.5, "vehicle": 2.1, "length": 4.2,
			"inside": [-4.6, 1.25, -2.6, 2.8], "kit": "ranger"},
		"desc": "Two rangers in jeeps tranquilize escaped dinosaurs and treat sick ones. The jeeps wait in the garage, which opens on the front.",
	},
	# The station before it had a garage, from a save of before 2026-12-13
	# where there was no room to grow it (BuildTool.grow_buildings).
	"ranger_station_small": {
		"name": "Ranger Station", "kind": "ranger", "salaries": 400, "hidden": true,
		"cost": 6000, "upkeep": 300, "size": Vector2i(2, 2), "color": Color(0.3, 0.45, 0.3),
		"desc": "Two rangers in jeeps tranquilize escaped dinosaurs and treat sick ones. This old station has no garage, so the jeeps park outside.",
	},
	"cleaning_hut": {
		"name": "Cleaning Hut", "kind": "cleaning", "salaries": 160,
		"cost": 2000, "upkeep": 100, "size": Vector2i(2, 2), "color": Color(0.35, 0.6, 0.85),
		"desc": "Two cleaners empty the bins and sweep the paths. A park copes with about 30 guests without cleaners, and each cleaner handles 80 more. Beyond that, guests start dropping litter. Cleaners sweep up whatever is dropped, wherever it lies. Must face a path.",
	},
	"bus_depot": {
		"name": "Bus Depot", "kind": "bus_depot", "salaries": 240,
		"cost": 6000, "upkeep": 300, "size": Vector2i(4, 2), "color": Color(0.2, 0.45, 0.75),
		"desc": "Houses two park buses that run a line round the Bus Stops nearest it (build at least two), so guests and staff can reach the far side of a big park. Lines meet at a shared stop, where riders change. A bus never crosses a fence. Must face a road.",
	},
	"bus_stop": {
		"name": "Bus Stop", "kind": "bus_stop",
		"cost": 400, "upkeep": 20, "size": Vector2i(2, 1), "color": Color(0.2, 0.45, 0.75),
		"desc": "Where guests and staff catch the park bus. Build two or more, each facing a road with a path beside it, and a Bus Depot. Guests take the bus when it saves them a long walk.",
	},
	# A workshop with a garage for its two trucks (Matt, 2026-12-13: "Currently
	# the trucks are parking in the road"): 5 x 3, the old 3 x 2 grown by the
	# two bays (`Garage`). "garage": where each truck stands in its bay, in the
	# model's own space (meters, the doors face +Z), and the line of the doors.
	"maintenance": {
		"name": "Maintenance Workshop", "kind": "maintenance", "salaries": 300,
		"cost": 5000, "upkeep": 300, "size": Vector2i(5, 3), "color": Color(0.85, 0.55, 0.15),
		"garage": {"bays": [Vector2(-2.69, 0.15), Vector2(0.53, 0.15)], "door": 2.9, "width": 2.6, "vehicle": 2.2, "length": 4.9,
			"inside": [-4.55, 2.1, -2.6, 2.85], "kit": "workshop"},
		"desc": "Two mechanics in trucks repair damaged fences and broken-down shops, stands and tours. The trucks wait in the garage, which opens on the front.",
	},
	# The workshop before it had a garage, from a save of before 2026-12-13
	# where there was no room to grow it (BuildTool.grow_buildings). Its trucks
	# park outside, as they did.
	"maintenance_small": {
		"name": "Maintenance Workshop", "kind": "maintenance", "salaries": 300, "hidden": true,
		"cost": 5000, "upkeep": 300, "size": Vector2i(3, 2), "color": Color(0.85, 0.55, 0.15),
		"desc": "Two mechanics in trucks repair damaged fences and broken-down shops, stands and tours. This old workshop has no garage, so the trucks park outside.",
	},
	"landscaping_shed": {
		"name": "Landscaping Shed", "kind": "landscaping", "salaries": 160,
		"cost": 2500, "upkeep": 120, "size": Vector2i(2, 2), "color": Color(0.36, 0.56, 0.26),
		"desc": "Two landscapers mow the grass along the paths and tend the gardens within 80 m. Long grass by the paths and neglected gardens put guests off. Needs no path.",
	},
	"guest_office": {
		"name": "Guest Services Office", "kind": "guest_services", "salaries": 200,
		"cost": 3000, "upkeep": 160, "size": Vector2i(2, 2), "color": Color(0.25, 0.5, 0.72),
		"desc": "Two staff survey guests and write the Feedback report: what guests think and where the park loses stars. Without one you see only the rating. Must face a path.",
	},
	"security_post": {
		"name": "Security Post", "kind": "security", "salaries": 360,
		"cost": 4000, "upkeep": 160, "size": Vector2i(2, 2), "color": Color(0.22, 0.3, 0.5),
		"desc": "Two guards patrol within 140 m and a third drives the cart. No theft from shops and the museum on their rounds. They calm guests who make a scene, up to 240 m away by cart. Guests feel safer near them. A loose dinosaur will not attack guests beside a guard. Guards give first aid. Must face a path.",
	},
	# Staff housing (Matt, 2026-12-10; `Staff._house`): three floors of
	# apartments. Staff with no bed in a lodge take Resort Hotel rooms free.
	# His cabin in a reserve (Matt, 2026-12-12: "replace the hut with a new building: cabin",
	# with an inside, a storage locker and a cot; a fal model). Saves' "camp_hut" loads as this.
	"camp_cabin": {
		"name": "Cabin", "kind": "hut", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(2, 2), "color": Color(0.5, 0.4, 0.3),
		"desc": "Your own cabin in the reserve, built from felled trees. Sleep safe on its cot and keep food and wood in its locker.",
	},
	# The abandoned research outpost in a nature reserve (Matt, 2026-12-12: "sparsely
	# placed and heavily overgrown buildings (not used in years)"; `Outpost` places them).
	# Kind "ruin": nobody works there, nothing is sold, the axe leaves them alone.
	"ruin_lab": {"name": "Old Laboratory", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(5, 3), "color": Color(0.6, 0.6, 0.5),
		"desc": "A field laboratory of the old research station, empty for decades."},
	"ruin_bunkhouse": {"name": "Old Bunkhouse", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(6, 3), "color": Color(0.5, 0.6, 0.5),
		"desc": "Where the old research station's crew slept, empty for decades."},
	"ruin_relay": {"name": "Radio Relay", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(4, 4), "color": Color(0.6, 0.55, 0.5),
		"desc": "The old research station's radio relay. Its radio could still reach the mainland."},
	"ruin_tank": {"name": "Old Water Tower", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(3, 3), "color": Color(0.55, 0.45, 0.4),
		"desc": "The old research station's water tower, rusted through."},
	"ruin_truck": {"name": "Abandoned Truck", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(2, 3), "color": Color(0.45, 0.5, 0.4),
		"desc": "A truck of the old research station, left where it stopped."},
	"ruin_shed": {"name": "Old Storage Shed", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(3, 2), "color": Color(0.55, 0.55, 0.5),
		"desc": "A storage shed of the old research station, half fallen in."},
	# The mechanic's garage (Matt, 2026-12-12: "an old mechanics shack with an old truck in the
	# garage"): one to an island. Its open bay is not part of the footprint (`Building.open_inside`).
	"ruin_garage": {"name": "Old Garage", "kind": "ruin", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(4, 4), "color": Color(0.55, 0.55, 0.5),
		"desc": "The old research station's motor garage, open on one side."},
	# A lookout tower he builds in a reserve from felled trees (2026-12-11, ours;
	# the Viewing Tower's model). Kind "lookout": Deck takes it for a tower.
	"camp_tower": {
		"name": "Lookout", "kind": "lookout", "cost": 0, "upkeep": 0, "hidden": true, "size": Vector2i(3, 3), "color": Color(0.5, 0.4, 0.3),
		"desc": "A lookout tower you built from felled trees. Climb it to see far and shoot from the rail. Nothing can reach you up there.",
	},
	# Marketing (Matt, 2026-12-11): always on, cheap. What each adds is Marketing's.
	"billboard": {
		"name": "Billboard", "kind": "billboard",
		"cost": 2000, "upkeep": 30, "size": Vector2i(2, 1), "color": Color(0.45, 0.35, 0.25),
		"desc": "A painted ad for the park. Each billboard brings a few more guests and lifts the park's reputation a little. Every extra one adds less than the last. Needs no path.",
	},
	"staff_lodge": {
		"name": "Employee Lodge", "kind": "lodge", "beds": 12,
		"cost": 8000, "upkeep": 120, "size": Vector2i(5, 4), "color": Color(0.9, 0.85, 0.72),
		"desc": "Three floors of apartments that house 12 employees. Each pays $20 a day in rent. Employees with no bed in a lodge take Resort Hotel rooms, two to a room, and pay nothing. With no bed anywhere, each costs $150 a day to bring over from the mainland. Needs no path.",
	},
	# The park manager's office (Manager): one per park, paid for by the
	# investors, and needed before the park can open (BuildTool.opening_problem).
	"park_hq": {
		"name": "Park Headquarters", "kind": "hq", "salaries": 500, "unique": true,
		"cost": 0, "upkeep": 160, "size": Vector2i(3, 3), "color": Color(0.55, 0.3, 0.22),
		"desc": "The park's offices, free from the investors. Dave, your park manager, works here. The park can't open without it. One per park.",
	},
}

## Where dig teams go. Only Ashfall is known at the start; the others must be
## surveyed first (a paleontology study, PALEO "survey"). Farther sites cost
## more, take longer and bring back rarer bones.
const DIG_SITES := {
	"ashfall": {
		"name": "Ashfall Badlands", "cost": 4000, "days": 0.4, "finds": Vector2i(2, 3),
		"species": {"deinonychus": 3, "thescelosaurus": 1, "deinosuchus": 1, "edmontosaurus": 1},
	},
	"kestrel": {
		"name": "Kestrel Ridge Quarry", "cost": 6000, "days": 0.6, "finds": Vector2i(2, 3),
		"species": {"deinosuchus": 3, "stegosaurus": 2, "deinonychus": 1, "thescelosaurus": 1},
	},
	"saltmarsh": {
		"name": "Saltmarsh Flats", "cost": 6000, "days": 0.6, "finds": Vector2i(2, 3),
		"species": {"allosaurus": 3, "stegosaurus": 2, "triceratops": 1},
	},
	"cypressbend": {
		"name": "Cypress Bend Clay Beds", "cost": 8000, "days": 0.8, "finds": Vector2i(2, 4),
		"species": {"ankylosaurus": 3, "triceratops": 3, "quetzalcoatlus": 2, "deinosuchus": 1},
	},
	"redmesa": {
		"name": "Red Mesa Basin", "cost": 9000, "days": 0.9, "finds": Vector2i(2, 4),
		"species": {"brachiosaurus": 3, "allosaurus": 2},
	},
	"amberdelta": {
		"name": "Amber Delta Sandstones", "cost": 12000, "days": 1.1, "finds": Vector2i(2, 4),
		"species": {"spinosaurus": 3, "deinonychus": 1, "edmontosaurus": 1},
	},
	"coldwater": {
		"name": "Coldwater Coulee", "cost": 13000, "days": 1.1, "finds": Vector2i(2, 4),
		"species": {"tyrannosaurus": 3, "triceratops": 1, "edmontosaurus": 1},
	},
}

## The paleontology program (Research.studies): the head paleontologist's
## team runs one study at a time, beside park development. Two kinds:
##   "site": a field survey that opens a dig site;
##   "species": embryology, which must be done before the first egg of that
##     species (and needs its genome at HATCH_GENOME first).
## Others improve the work ("teams": extra dig teams). "needs" lists studies
## to finish first. The embryology studies are a chain, so species always
## come in one order (Matt, 2026-12-08, 2026-12-10 and 2026-12-12, when he
## swapped Triceratops and Deinosuchus): Edmontosaurus (known from the start),
## Deinonychus, Thescelosaurus, Deinosuchus, Stegosaurus, Allosaurus,
## Ankylosaurus, Triceratops, Quetzalcoatlus, Brachiosaurus, Spinosaurus,
## Tyrannosaurus. The embryology costs and days go by place in the chain, not
## by species; SPECIES is listed in that order and the dig sites open in step
## with it (Deinosuchus at Kestrel Ridge, Triceratops at Cypress Bend). These carry the long climb to the top predators: about
## 33 park days of studies with one Fossil Lab ($258k in all), faster with
## more labs (Research.study_rate). Measured by --paleotest (modeled income)
## on 2026-12-10, with the two new species in the chain and the later studies
## shortened to make room: both Spinosaurus and Tyrannosaurus can be hatched
## after about 4.3 hours of play with one lab, 3.7 with two, 3.4 building up
## to five (figures from before the 2026-12-11 and 2026-12-12 changes; see
## docs/concepts/research.md for the latest). (The advice picks
## studies by worth, so the early figures move a good deal with any change.)
const PALEO := {
	"survey_kestrel": {"name": "Survey Kestrel Ridge", "site": "kestrel", "cost": 5000, "days": 1.3,
		"desc": "Map the quarry's bone beds, cut through an old river channel: Deinosuchus and Stegosaurus, with a few Deinonychus."},
	"survey_saltmarsh": {"name": "Survey Saltmarsh Flats", "site": "saltmarsh", "cost": 5000, "days": 1.3,
		"desc": "Find where the tidal flats hold bones: Allosaurus, with some Stegosaurus."},
	"field_camp": {"name": "Field Camp", "teams": 1, "cost": 13000, "days": 1.9, "needs": ["survey_kestrel"],
		"desc": "A permanent camp and a third dig team in the field."},
	"embryo_deinonychus": {"name": "Raptor Embryology", "species": "deinonychus", "cost": 4000, "days": 0.9,
		"desc": "The park's second species and its first carnivore: a viable Deinonychus embryo."},
	"embryo_thescelosaurus": {"name": "Ornithopod Embryology", "species": "thescelosaurus", "cost": 4000, "days": 0.4, "needs": ["embryo_deinonychus"],
		"desc": "A small, quick herbivore that breeds fast: a viable Thescelosaurus embryo."},
	"embryo_deinosuchus": {"name": "Crocodilian Embryology", "species": "deinosuchus", "cost": 5000, "days": 1.2, "needs": ["embryo_thescelosaurus"],
		"desc": "A leathery egg the size of a melon: a viable Deinosuchus embryo."},
	"embryo_stegosaurus": {"name": "Stegosaur Embryology", "species": "stegosaurus", "cost": 8000, "days": 1.6, "needs": ["embryo_deinosuchus"],
		"desc": "Grow a viable Stegosaurus embryo from the decoded genome."},
	"survey_redmesa": {"name": "Survey Red Mesa Basin", "site": "redmesa", "cost": 14000, "days": 2.5, "needs": ["survey_kestrel"],
		"desc": "A remote basin of giants: Brachiosaurus and Allosaurus."},
	"embryo_allosaurus": {"name": "Large Theropod Embryology", "species": "allosaurus", "cost": 17000, "days": 2.5, "needs": ["embryo_stegosaurus"],
		"desc": "The first big carnivore: a viable Allosaurus embryo."},
	"survey_cypressbend": {"name": "Survey Cypress Bend", "site": "cypressbend", "cost": 6000, "days": 1.0, "needs": ["survey_saltmarsh"],
		"desc": "An old river mouth full of horns and armor: Triceratops, Ankylosaurus and the pterosaur Quetzalcoatlus."},
	"embryo_ankylosaurus": {"name": "Ankylosaur Embryology", "species": "ankylosaurus", "cost": 12000, "days": 1.8, "needs": ["embryo_allosaurus"],
		"desc": "Armor that grows with the animal: a viable Ankylosaurus embryo."},
	"embryo_triceratops": {"name": "Ceratopsian Embryology", "species": "triceratops", "cost": 13000, "days": 2.0, "needs": ["embryo_ankylosaurus"],
		"desc": "Grow a viable Triceratops embryo from the decoded genome."},
	"embryo_quetzalcoatlus": {"name": "Pterosaur Embryology", "species": "quetzalcoatlus", "cost": 14000, "days": 1.0, "needs": ["embryo_triceratops"],
		"desc": "Not a dinosaur but a flying reptile with a wingspan of 10 m: a viable Quetzalcoatlus embryo."},
	"embryo_brachiosaurus": {"name": "Sauropod Embryology", "species": "brachiosaurus", "cost": 23000, "days": 2.3, "needs": ["embryo_quetzalcoatlus"],
		"desc": "An egg for an animal that grows to fifty tons: a viable Brachiosaurus embryo."},
	"survey_amberdelta": {"name": "Survey Amber Delta", "site": "amberdelta", "cost": 25000, "days": 2.6, "needs": ["survey_saltmarsh", "survey_redmesa"],
		"desc": "An old river delta far inland: Spinosaurus."},
	"survey_coldwater": {"name": "Survey Coldwater Coulee", "site": "coldwater", "cost": 28000, "days": 2.6, "needs": ["survey_amberdelta"],
		"desc": "A deep northern coulee: Tyrannosaurus."},
	"embryo_spinosaurus": {"name": "Spinosaur Embryology", "species": "spinosaurus", "cost": 38000, "days": 2.8, "needs": ["embryo_brachiosaurus"],
		"desc": "The strangest carnivore of all: a viable Spinosaurus embryo."},
	"embryo_tyrannosaurus": {"name": "Tyrannosaur Embryology", "species": "tyrannosaurus", "cost": 42000, "days": 3.2, "needs": ["embryo_spinosaurus"],
		"desc": "The tyrant: a viable Tyrannosaurus embryo."},
}


## The study that opens a dig site ("" if it is known from the start).
static func survey_for(site: String) -> String:
	for id: String in PALEO:
		if String(PALEO[id].get("site", "")) == site:
			return id
	return ""


## The embryology study a species needs before its first egg ("" if none).
static func embryo_for(sp: String) -> String:
	for id: String in PALEO:
		if String(PALEO[id].get("species", "")) == sp:
			return id
	return ""

## Park development: research projects that unlock buildings and tools. A
## building type or tool that no project lists is available from the start.
## "unlocks" holds building types and tool names ("track"); "needs" lists
## projects that must be finished first. One project runs at a time.
const TECH := {
	"guest_services": {"name": "Guest Services", "cost": 4000, "days": 0.25,
		"unlocks": ["souvenir_shop", "garden", "grand_garden", "flower_garden", "topiary", "statue", "fossil_display", "gazebo", "dig_pit", "playground", "shelter"],
		"desc": "Gift shops, gardens, sculptures, play areas and storm shelters for a more comfortable visit."},
	"sanitation": {"name": "Sanitation", "cost": 3000, "days": 0.2,
		"unlocks": ["cleaning_hut"],
		"desc": "Cleaning crews to keep the paths tidy as the crowds grow."},
	"engineering": {"name": "Engineering", "cost": 5000, "days": 0.3,
		"unlocks": ["maintenance", "road", "bridge_foot", "bridge_road"],
		"desc": "Mechanics to mend fences and fix broken-down buildings. Also service roads and bridges."},
	"catering": {"name": "Catering", "cost": 8000, "days": 0.4, "needs": ["guest_services"],
		"unlocks": ["restaurant"],
		"desc": "Sit-down restaurants: a full meal, a drink and a rest in one stop."},
	"safari": {"name": "Safari Tours", "cost": 8000, "days": 0.4, "needs": ["engineering"],
		"unlocks": ["tour_station", "track"],
		"desc": "Jeep tours that drive guests right through the enclosures."},
	"exhibits": {"name": "Exhibits", "cost": 10000, "days": 0.5, "needs": ["guest_services"],
		"unlocks": ["fossil_museum", "viewing_tower"],
		"desc": "A fossil museum that thrills guests even in a park with few dinosaurs, and a viewing tower that sees across a whole enclosure."},
	"ballooning": {"name": "Ballooning", "cost": 9000, "days": 0.4, "needs": ["exhibits"],
		"unlocks": ["balloon_field"],
		"desc": "Hot air balloon rides: a basketful of guests drifts over the enclosures and sees the animals from above."},
	"security": {"name": "Security", "cost": 12000, "days": 0.5, "needs": ["engineering"],
		"unlocks": ["high_fence", "security_post"],
		"desc": "High-security fences: six times as strong, and the only fence that holds Brachiosaurus, Spinosaurus and Tyrannosaurus. Also Security Posts, whose guards protect guests when a dinosaur gets out."},
	"transit": {"name": "Transit", "cost": 10000, "days": 0.5, "needs": ["engineering"],
		"unlocks": ["bus_depot", "bus_stop"],
		"desc": "A park bus. Guests walk only a few hundred meters a day, so a big park needs one to reach its far side."},
	"immersion": {"name": "Immersion", "cost": 15000, "days": 0.6, "needs": ["exhibits", "security"],
		"unlocks": ["viewing_dome", "dome_entrance"],
		"desc": "A glass viewing dome inside an enclosure, reached by tunnel: the most thrilling way to see the animals."},
	"hospitality": {"name": "Hospitality", "cost": 20000, "days": 0.75, "needs": ["catering"],
		"unlocks": ["resort"],
		"desc": "A resort hotel where guests stay the night and spend well."},
	"medical": {"name": "Medical Care", "cost": 3000, "days": 0.2,
		"unlocks": ["first_aid"],
		"desc": "First aid clinics with paramedics, for guests who are taken ill or hurt."},
	# Called "Air Rescue" until Matt renamed it (2026-12-13); the key stays for saves.
	"air_rescue": {"name": "Helicopter", "cost": 15000, "days": 0.5, "needs": ["medical", "engineering"],
		"unlocks": ["helipad"],
		"desc": "The park's helicopter and its pad. It moves sleeping dinosaurs, flies guests to care and rangers to loose dinosaurs, and you can fly it yourself."},
}


## The research project that unlocks a building type or tool, or "" if it is
## available from the start.
static func tech_for(key: String) -> String:
	for id: String in TECH:
		if (TECH[id]["unlocks"] as Array).has(key):
			return id
	return ""


## Display names of what a project unlocks.
static func tech_unlock_names(id: String) -> Array[String]:
	var out: Array[String] = []
	for key: String in TECH[id]["unlocks"]:
		if BUILDINGS.has(key):
			out.append(String(BUILDINGS[key]["name"]))
		elif key == "track":
			out.append("Tour Track")
		elif key == "road":
			out.append("Roads")
		elif key == "bridge_foot":
			out.append("Footbridges")
		elif key == "bridge_road":
			out.append("Road Bridges")
		elif key == "high_fence":
			out.append("High-Security Fence")
		else:
			out.append(key.capitalize())
	return out


## Guest thoughts: key -> [text, is_positive]. "saw:<species>" is generated.
const THOUGHTS := {
	"platform": ["Great view from the viewing platform", true],
	"tour": ["The safari tour was amazing", true],
	"food": ["Enjoyed the food", true],
	"souvenir": ["Bought a nice souvenir", true],
	"value": ["Great value for the ticket price", true],
	"sent_home": ["The park closed early and we were sent home", false],
	"few_dinos": ["Hardly saw any dinosaurs", false],
	"hidden_dino": ["Could hardly see the dinosaurs for the trees", false],
	"unhappy_dino": ["One of the dinosaurs looked miserable in its pen", false],
	"saw_hunt": ["Watched a predator hunt and feed", true],
	"saw_swim": ["Watched a dinosaur swim and fish", true],
	"saw_giant": ["Watched a Brachiosaurus feed high in a giant tree", true],
	"saw_newborn": ["Saw a newly hatched dinosaur", true],
	"no_food": ["Was hungry and couldn't find food", false],
	"no_restroom": ["Couldn't find a restroom", false],
	"expensive": ["The ticket was too expensive", false],
	"escape": ["Terrified by an escaped dinosaur", false],
	"dead_dino": ["Upset by a dead dinosaur", false],
	"sick_dino": ["Worried about a sick dinosaur", false],
	"storm": ["Got soaked in a storm with no shelter", false],
	"crowded": ["The park was too crowded", false],
	"queue": ["The tour queue was too long", false],
	"balloon_queue": ["The queue for the balloon ride was too long", false],
	"bus": ["Took the park bus", true],
	"tower": ["The view from the tower was breathtaking", true],
	"dome": ["Came face to face with dinosaurs in the viewing dome", true],
	"balloon": ["Floated over the dinosaurs in a hot air balloon", true],
	"bus_slow": ["Waited ages for a bus that never came", false],
	"death": ["A guest was killed by a dinosaur", false],
	"drink": ["Had a refreshing drink", true],
	"no_drink": ["Was thirsty and couldn't find a drink", false],
	"meal": ["Had a lovely meal at the restaurant", true],
	"rested": ["Had a nice sit-down", true],
	"no_seat": ["Got tired with nowhere to sit", false],
	"far_food": ["Got very hungry: food was too far to walk to", false],
	"far_drink": ["Got very thirsty: drinks were too far to walk to", false],
	"far_restroom": ["The restrooms were too far away", false],
	"far_seat": ["Got worn out: too far between places to sit", false],
	"garden": ["Loved the gardens", true],
	"sculpture": ["Liked the sculptures", true],
	"gazebo": ["The gazebo was a pretty spot", true],
	"dig_pit": ["Dug up a dinosaur bone in the dig pit", true],
	"playground": ["Had a great time on the dinosaur playground", true],
	"kids_played": ["The children loved the play areas", true],
	"museum": ["The fossil museum was fascinating", true],
	"resort": ["Stayed the night at the resort", true],
	"pricey_food": ["The food was overpriced", false],
	"pricey_drink": ["The drinks were overpriced", false],
	"pricey_souvenir": ["The souvenirs were overpriced", false],
	"pricey_tour": ["The safari tour cost too much", false],
	"pricey_museum": ["The museum charged too much", false],
	"pricey_room": ["The resort rooms were too expensive", false],
	"dirty": ["The paths were covered in litter", false],
	"broken": ["Something I wanted to use was broken", false],
	"overgrown": ["The grass by the paths was overgrown", false],
	"saw_wild": ["Spotted wild goats and pigs near the path", true],
	"wild_pests": ["Goats and pigs were all over the place", false],
	"neglected_garden": ["The gardens looked neglected", false],
	"treated": ["Was well looked after by the park's first aiders", true],
	"airlifted": ["Was flown to hospital by the park's air ambulance", true],
	"no_help": ["Was taken ill and no first aid came in time", false],
	"no_medic": ["Saw a guest collapse and no help came", false],
	"medic_quick": ["Saw the medics help a guest who collapsed", true],
	"met_owner": ["Met the park owner", true],
	"saw_guard": ["Felt safe with security about", true],
	"guard_help": ["Security kept us safe when a dinosaur got out", true],
	"rowdy_guest": ["A guest made an ugly scene and nobody dealt with it", false],
	"launch_flop": ["Came for the big launch and it wasn't there", false],
	# What guests came for (Taste, Visitor._taste_verdict, Visitor.saw_kill).
	"taste_thrill": ["Got the thrills I came for", true],
	"taste_no_thrill": ["Came for the carnivores and hardly saw one", false],
	"taste_nature": ["Loved the herds and the green spaces", true],
	"taste_no_nature": ["Hoped for more herbivores and gardens", false],
	"taste_family": ["A great day out for the family", true],
	"taste_no_family": ["Not much to do besides look at the dinosaurs", false],
	"taste_learner": ["Learned a lot about the dinosaurs", true],
	"taste_no_learner": ["Hoped to learn more: few species and no museum", false],
	"saw_kill": ["Saw a carnivore bring down a dinosaur", true],
	"kill_upset": ["Had to watch a dinosaur being killed", false],
}

const PARTS: Array[String] = ["Dinosaurs", "Amenities", "Value", "Safety", "Weather", "Crowding", "Cleanliness", "Scenery"]
## Money that counts as operating income (one-offs like rewards and refunds do not).
const INCOME_CATEGORIES: Array[String] = ["Tickets", "Food & drink", "Souvenirs", "Tours", "Museum", "Resort", "Staff rent"]
## Costs that count against operating profit.
const RUNNING_CATEGORIES: Array[String] = ["Upkeep", "Salaries", "Staff work", "Staff transport", "Compensation", "Marketing"]
## How a guest's happiness (0..1; the park rating is its average x 5 stars) is
## made up. A guest with no complaints who saw nothing scores BASE (2 stars);
## dinosaurs add up to DINO_HAPPINESS (2.25 stars), amenities up to
## AMENITY_HAPPINESS (1 star) and good value up to VALUE_HAPPINESS (half a
## star), so a thrilled, well-looked-after guest tops 5. Problems take stars
## off: the *_PENALTY values are the most each can cost.
const BASE_HAPPINESS := 0.4
const DINO_HAPPINESS := 0.45
const AMENITY_HAPPINESS := 0.2
const VALUE_HAPPINESS := 0.1
## What a visit felt worth, as a share of the fair ticket: a dull day, the
## extra for a thrilling one, and a safari ride. The old value term used
## these same shares.
const WORTH_DULL := 0.4
const WORTH_SPAN := 1.4
const WORTH_TOUR := 0.24
## Dollars of gap (felt worth against the fair ticket, or a price past the
## poor-value line) that move the value score by 1.
const VALUE_SCALE := 2.4
## A price this many times what the visit felt worth is poor value. Below
## that, the guest paid what he chose and the rating does not fall for it.
const VALUE_OVER := 1.5
## Most a poor-value ticket can cost. A quarter of the old −0.25 floor,
## about a third of a star. Matt, 2026-12-16.
const VALUE_POOR := 0.0625
## Each kind of purchase he found too dear, and the most those can cost
## together. A quarter of the old 0.04 and 0.12. He still does not buy past
## what he will pay.
const VALUE_GRIPE := 0.01
const VALUE_GRIPE_CAP := 0.03
const NEEDS_PENALTY := 0.6        # per point of unmet hunger / thirst / bladder / rest
const DEAD_DINO_PENALTY := 0.04
const SICK_DINO_PENALTY := 0.015
const NO_HELP_PENALTY := 0.3       # taken ill and nobody came in time
const NO_MEDIC_PENALTY := 0.05     # saw that happen to someone else
const OWNER_HAPPINESS := 0.05      # talked to the park owner (walk mode)
const GUARD_HAPPINESS := 0.03      # passed a security guard on his round (Safety)
const ROWDY_PENALTY := 0.06        # near a guest's scene that security did not come to (Safety)
const STORM_PENALTY := 0.08
const CLOSED_PENALTY := 0.05     # sent home early because the park was closed (Value)
const LAUNCH_FLOP_PENALTY := 0.06  # came on a launch day for something that was not there (Value; Marketing)
## A newly hatched animal is the talk of the mainland: it counts NEWBORN_WOW
## times an adult at first, easing to the usual by NEWBORN_DAYS (Dinosaur.wow).
const NEWBORN_WOW := 1.5
const NEWBORN_DAYS := 2.0
const CROWD_PENALTY := 0.08
const CROWD_START := 2.5          # guests per path tile before anyone minds
const LITTER_PENALTY := 0.12
## Scenery (landscapers): long grass beside the paths, and a neglected garden.
const GRASS_PENALTY := 0.06
# Wild goats and pigs (Matt, 2026-12-09), counted only within WILD_NEAR meters
# of the guest: up to WILD_FEW are a pleasant sight, WILD_MANY or more a nuisance.
const WILD_NEAR := 16.0
const WILD_FEW := 4
const WILD_MANY := 7
const WILD_HAPPINESS := 0.02
const WILD_PENALTY := 0.05
const MEAT_REBATE := 100      # off the day's restaurant upkeep per goat or pig shot from the helicopter
const GARDEN_PENALTY := 0.03
## What the decorations a guest has walked past add to Amenities, by how many
## kinds he has seen (the last figure for that many or more).
const SCENERY_GAIN: Array[float] = [0.0, 0.03, 0.045, 0.055, 0.06]
const SCENERY_NEAR := 12.0

static func scenery_gain(kinds: int) -> float:
	return SCENERY_GAIN[clampi(kinds, 0, SCENERY_GAIN.size() - 1)]

## Play areas: what each kind (dig pit, playground) adds to Amenities, on top
## of AMENITY_HAPPINESS, for a child who played there and for the rest of the
## child's party. A second one of a kind adds nothing.
const PLAY_CHILD := 0.04
const PLAY_FAMILY := 0.02
const PLAY_TIME := 14.0       # game-seconds a party stays

const OBJECTIVES: Array[Dictionary] = [
	{"id": "open", "text": "Open the park: build the Park Entrance (it needs a Park Headquarters and a dinosaur in an exhibit first)", "reward": 0},
	{"id": "first_dino", "text": "Release your first dinosaur", "reward": 2000},
	{"id": "guests30", "text": "Have 30 guests in the park at once", "reward": 3000},
	{"id": "expedition", "text": "Complete a fossil expedition", "reward": 3000},
	{"id": "tech1", "text": "Finish a park development project (Engineering)", "reward": 3000},
	{"id": "species3", "text": "Exhibit 3 different species", "reward": 8000},
	{"id": "rating3", "text": "Reach a park rating of 3.0", "reward": 5000},
	{"id": "guests100", "text": "Have 100 guests in the park at once", "reward": 10000},
	{"id": "profit5k", "text": "Earn a daily operating profit of $10,000", "reward": 10000},
	{"id": "rating45", "text": "Reach a park rating of 4.5", "reward": 15000},
	{"id": "species6", "text": "Exhibit 6 different species", "reward": 30000},
	{"id": "species_all", "text": "Exhibit every species", "reward": 40000},
]

# --- State -------------------------------------------------------------------
var money := START_MONEY
var speed := 1.0
## --nodraw (balance runs): nothing is drawn or posed, only simulated. Headless only.
var no_draw := false
var day := 1
var day_time := 0.3          # 0..1 through the current day
## A nature reserve has real nights (Matt, 2026-12-11): at 22:00 the clock is
## held at the day's end, fully dark, for NIGHT_LENGTH game-seconds (eight
## hours at the daytime rate), and the next day starts at 06:00 when it runs
## out. Game-seconds of night left, 0 by day and always 0 in a park.
const NIGHT_LENGTH := 240.0
const NIGHT_HOLD := 0.99999
var night_left := 0.0
var rating := 0.0            # 0..5
var entrance_fee := START_FEE
var child_ticket := CHILD_TICKET   # share of the ticket a child pays
var senior_ticket := SENIOR_TICKET # share of the ticket a senior pays
## The owner is inside a building (Interior): main lights the room, not the park.
var indoors := false
var visitors_total := 0
var visitor_deaths := 0
var crowding := 0.0          # guests per path tile
var finance_today := {}      # category -> signed amount
var finance_yesterday := {}
var last_profit := 0
var meat_rebate := 0         # taken off yesterday's restaurant upkeep for livestock shot from the helicopter
## The park is closed for now (the player's switch in Park & Tickets, or Dave's
## advice when a dangerous animal is loose): nobody comes in, and day guests
## make for the gate (Visitor: thought "sent_home"). Resort guests stay.
var closed := false
## A nature reserve (Matt, 2026-12-09): no park, no guests, no money. The
## island belongs to the animals (scripts/wildlife.gd, `Game.wildlife`): the
## player shapes the ground, releases dinosaurs and livestock and watches.
## Chosen with the new park (`pending_reserve`), saved.
var reserve := false
## The seed the island was made from (Matt, 2026-12-11: the player browses
## seeds on the title's New park and may share one), saved; -1 in parks from
## before then.
var island_seed := -1
## One row per finished day, oldest first, the last HISTORY_DAYS: {"day",
## "rating" (the day's mean, -1 with no guests), "guests" (most at once),
## "profit" (operating), "money", "fee"}. The graphs in the Park & Tickets
## and Finances windows (Hud.Graph) are drawn from it.
var history: Array[Dictionary] = []
const HISTORY_DAYS := 60
var peak_today := 0
var _rating_sum := 0.0
var _rating_time := 0.0
## The day length of the save being loaded (older saves: OLD_DAY_LENGTH). State
## kept as a moment in days (grass, garden care) is moved by `day_rescale`.
var loaded_day_length := DAY_LENGTH
var feedback: Array[Dictionary] = []   # last guests: {"h", "parts", "thoughts"}
var tool_hint := ""
## Cells per side of the park being played (set when its terrain is made).
var map_cells := 256

var terrain: Terrain
var map: ParkMap
var entities: Node3D
var research: Research
var events: Events
var staff: Staff
var medical: Medical
var security: Security
## Marketing, reputation and the press (scripts/marketing.gd); parks only.
var marketing: Marketing
var livestock: Livestock
var fishery: Fishery
var titan: Titan
var plot: Plot
## The park manager's advice (scripts/manager.gd); silent without a Park Headquarters.
var manager: Manager
## The head paleontologist's advice on dinosaur research (scripts/paleontologist.gd); silent without one.
var paleo: Paleontologist
## The park's owner on foot (walk mode); always present, shown only while walking.
var player: Player = null
var fx: Effects
var dinosaurs: Array[Dinosaur] = []
var visitors: Array[Visitor] = []
var buildings: Array[Building] = []
var selected: Object = null
## The share of the ticket a guest of this age group pays (1 for adults).
func concession(age: String) -> float:
	match age:
		"Child":
			return child_ticket
		"Senior":
			return senior_ticket
	return 1.0


func set_concession(age: String, share: float) -> void:
	if age == "Child":
		child_ticket = clampf(share, 0.0, 1.0)
	elif age == "Senior":
		senior_ticket = clampf(share, 0.0, 1.0)


## The ticket a guest of this age group pays at the gate, rounded to the dollar.
func ticket_for(age: String) -> int:
	return roundi(entrance_fee * concession(age))


## The mean ticket over the guests who come (Party.age_share): what the crowd
## at home weighs when deciding whether to come.
func mean_ticket() -> float:
	var t := 0.0
	for age: String in ["Child", "Adult", "Senior"]:
		t += ticket_for(age) * Party.age_share(age)
	return t


## What the visit felt worth, in dollars. A dull day is WORTH_DULL of the fair
## ticket and a thrilling one adds WORTH_SPAN, plus WORTH_TOUR for a safari.
func felt_worth(excitement: float, rode_tour: bool) -> float:
	var e := clampf(excitement, 0.0, 1.0)
	return FEE_ANCHOR * (WORTH_DULL + WORTH_SPAN * e + (WORTH_TOUR if rode_tour else 0.0))


## The Value part of happiness from the ticket this guest already paid.
## A good visit is worth up to VALUE_HAPPINESS against a fair ticket, and
## raising the price does not take that away. A child's or senior's discount
## does not add a further bump. Only a price well above what the visit gave
## him (VALUE_OVER times that worth) takes anything off, and at most
## VALUE_POOR. Matt, 2026-12-16: the ticket sets how many come.
func ticket_value(excitement: float, rode_tour: bool, ticket: float) -> float:
	var worth := felt_worth(excitement, rode_tour)
	var bargain := clampf((worth - FEE_ANCHOR) / (FEE_ANCHOR * VALUE_SCALE), 0.0, VALUE_HAPPINESS)
	if ticket <= worth * VALUE_OVER:
		return bargain
	var over := (ticket - worth * VALUE_OVER) / (FEE_ANCHOR * VALUE_SCALE)
	return bargain - clampf(over, 0.0, VALUE_POOR)


## The Value part from shops, rides and rooms he found too dear. `kinds` is
## how many different complaints he has.
func purchase_value(kinds: int) -> float:
	return -minf(VALUE_GRIPE_CAP, VALUE_GRIPE * float(maxi(0, kinds)))


## Player-set prices by building type (shops, tours, museum, resort). Every
## building of a type charges the same; types not listed use the fair price.
var type_prices := {}
## The day each type's price was last changed (type -> day), so the books can
## show what a change did.
var price_days := {}
## What the owner has heard of each staff character's story (StaffStory): id -> [node].
var stories := {}

## Set before reloading the scene to load a saved park. Survives reset().
var pending_load := {}
## Scratch space for multi-stage automated tests. Survives reset().
var test_state := {}
## Exercises (scripts/exercises.gd): the scenario to set up on the next scene
## load (survives reset()), and the one being played (null in a free park).
var pending_exercise := ""
## Missions (scripts/missions.gd): the one chosen on the title, and the one being played.
var pending_mission := ""
var mission: Missions = null
var exercise: Exercises = null
## The next new park is a nature reserve (the title's New park choice). Survives reset().
var pending_reserve := false
## The island seed chosen on the title's New park (-1: the usual). Survives reset().
var pending_seed := -1
var wildlife: Wildlife

# --- Modes -------------------------------------------------------------------
# What is being played (2026-12-13, shared mechanics item 18): a park, an
# exercise (a park with a goal, `exercise`), a nature reserve, or a mission
# (`mission`, played on a reserve's island). `reserve` says what the island
# is: wild herds instead of exhibits, no guests, no money. Which mechanics a
# mode has is RULES, asked with `has(rule)`, so bringing a mechanic to another
# mode is one line there, not another check where it is used. The native
# library gets the reserve flag itself (`Animals` `set_env`) and decides
# desperation and sea water by it.

const PARK := 1
const EXERCISE := 2
const RESERVE := 4
const MISSION := 8
const MODE_NAMES := {PARK: "park", EXERCISE: "exercise", RESERVE: "reserve", MISSION: "mission"}

## The modes each mechanic is part of. `--menutest` checks that every
## `has(&"...")` in the scripts names one of these.
const RULES := {
	&"money": PARK | EXERCISE,            # money and the books (a reserve builds and releases for free)
	&"guests": PARK | EXERCISE,           # guests come, and react to what they see
	&"staff": PARK | EXERCISE,            # the park's staff: shifts and commutes, rangers spaying
	&"park_events": PARK | EXERCISE,      # illness, breakdowns, objectives, security incidents
	&"advisers": PARK | EXERCISE,         # Dave's and Paula's advice
	&"marketing": PARK | EXERCISE,        # campaigns, reputation and the press
	&"staff_talk": PARK | EXERCISE,       # staff characters and their stories (StaffStory)
	&"achievements": PARK | EXERCISE,     # earned and kept (an exercise's only by its win: Achievements)
	&"story": PARK,                       # the island's story (Plot)
	&"giant": PARK,                       # the giant tyrannosaur's visits (Titan)
	&"saving": PARK | EXERCISE | RESERVE, # saving and autosaves (a mission is started again instead)
	&"survival": RESERVE | MISSION,       # the owner lives off the land: needs that can kill him, a life that ends, his kills
	&"ailments": RESERVE,                 # his injuries and sickness (Ailments)
	&"kit": RESERVE | MISSION,            # rifle, axe, spear, snares, torch, building on foot
	&"stealth": RESERVE | MISSION,        # crouching and lying down, how near he is noticed
	&"wary": RESERVE | MISSION,           # wild animals keep their distance from him
	&"nights": RESERVE | MISSION,         # real nights (NIGHT_LENGTH)
	&"hunts_give_up": RESERVE | MISSION,  # a chase not won in time is given up (Wildlife.CHASE)
	&"wild_build": RESERVE | MISSION,     # the reserve's build tools (Hud.reserve_categories)
	&"all_research": RESERVE | MISSION,   # every species and building from the start
	&"outpost": RESERVE,                  # the abandoned outpost and the rescue (Outpost)
}


## The mode being played, one of MODE_NAMES's bits.
func mode_bit() -> int:
	if reserve:
		return MISSION if in_mission() else RESERVE
	return EXERCISE if exercise != null else PARK


## "park", "exercise", "reserve" or "mission".
func mode() -> String:
	return MODE_NAMES[mode_bit()]


## A mission is being played (`mission` is its node).
func in_mission() -> bool:
	return mission != null and is_instance_valid(mission)


## Whether the mode being played has `rule` (a key of RULES).
func has(rule: StringName) -> bool:
	return int(RULES[rule]) & mode_bit() != 0

var _speed_before_pause := 1.0
var _holds: Array = []          # what has paused the game for the player (`hold`): dialogs, the Esc menu
var _held_speed := 1.0         # the speed before the first of them
var _dino_counter := 0
var _visitor_counter := 0
var _no_money_warned_at := -10.0


## Applies the render distance to every building and dinosaur.
func apply_view_distance() -> void:
	for b in buildings:
		set_view_range(b)
	for d in dinosaurs:
		set_view_range(d)


## Hides `node`'s meshes beyond the render distance (fog hides the cut).
static func set_view_range(node: Node) -> void:
	var d := Settings.view_distance() * 0.9
	for c in node.get_children():
		if c is GeometryInstance3D:
			(c as GeometryInstance3D).visibility_range_end = d
		if c.get_child_count() > 0:
			set_view_range(c)


## What guests think fair for a price key: a building type, or one item of
## a shop that sells several ("souvenir_shop/plush", ShopItems).
func fair_of(key: String) -> int:
	if ShopItems.is_item_key(key):
		return ShopItems.fair(key)
	return int(BUILDINGS[key].get("price", 0)) if BUILDINGS.has(key) else 0


## What buildings of `type` charge, or what an item costs ("type/item").
func price_of(type: String) -> int:
	return int(type_prices.get(type, fair_of(type)))


## Every price the player sets, in the order the Park window lists them.
func price_keys() -> Array[String]:
	return ShopItems.price_keys()


## A price key's name: the building type's, or the item's.
func price_name(key: String) -> String:
	if ShopItems.is_item_key(key):
		var it := ShopItems.item(key)
		return ShopItems.name_of(it) if not it.is_empty() else key
	return String(BUILDINGS[key]["name"]) if BUILDINGS.has(key) else key


## The day the price of `type` or of any of its items last changed (-1: never).
func price_day(type: String) -> int:
	var d := int(price_days.get(type, -1))
	for it: Dictionary in ShopItems.of(type):
		d = maxi(d, int(price_days.get(ShopItems.key(type, String(it["id"])), -1)))
	return d


## Sets the price for every building of `type`, built now or later, or of
## one item ("type/item") at every shop of its type. A whole shop that sells
## items has no price of its own: a value given for it moves onto its items
## as the old one-price shops' did (ShopItems.migrate).
func set_type_price(type: String, value: int) -> void:
	if ShopItems.has_items(type):
		var each := {type: value}
		ShopItems.migrate(each, {})
		for k: String in each:
			set_type_price(k, int(each[k]))
		return
	if value != price_of(type):
		price_days[type] = day
	type_prices[type] = value
	for b in buildings:
		if b.type == type:
			b.price = value


func reset() -> void:
	indoors = false   # a park loaded from inside a building starts out of doors
	Exhibit.clear()
	ParkSim.need_marks.clear()
	notices.clear()
	type_prices = {}
	price_days = {}
	stories = {}
	money = START_MONEY
	speed = 1.0
	day = 1
	day_time = 0.3
	night_left = 0.0
	Camp.reset()
	Outpost.reset()
	rating = 0.0
	entrance_fee = START_FEE
	child_ticket = CHILD_TICKET
	senior_ticket = SENIOR_TICKET
	visitors_total = 0
	visitor_deaths = 0
	crowding = 0.0
	finance_today = {}
	finance_yesterday = {}
	last_profit = 0
	closed = false
	reserve = false
	history.clear()
	peak_today = 0
	_rating_sum = 0.0
	_rating_time = 0.0
	feedback.clear()
	tool_hint = ""
	dinosaurs.clear()
	visitors.clear()
	buildings.clear()
	selected = null
	_speed_before_pause = 1.0
	_holds.clear()
	_dino_counter = 0
	_visitor_counter = 0


func to_dict() -> Dictionary:
	return {
		"money": money, "day": day, "day_time": day_time, "night_left": night_left, "entrance_fee": entrance_fee, "child_ticket": child_ticket, "senior_ticket": senior_ticket,
		"visitors_total": visitors_total, "visitor_deaths": visitor_deaths,
		"finance_today": finance_today, "finance_yesterday": finance_yesterday,
		"last_profit": last_profit, "feedback": feedback,
		"dino_counter": _dino_counter, "visitor_counter": _visitor_counter,
		"prices": type_prices, "price_days": price_days, "day_length": DAY_LENGTH,
		"closed": closed, "history": history, "peak_today": peak_today, "rating_day": [_rating_sum, _rating_time], "reserve": reserve, "stories": stories, "seed": island_seed,
	}


func from_dict(d: Dictionary) -> void:
	money = int(d.get("money", START_MONEY))
	day = int(d.get("day", 1))
	day_time = float(d.get("day_time", 0.3))
	night_left = float(d.get("night_left", 0.0))
	loaded_day_length = float(d.get("day_length", OLD_DAY_LENGTH))
	entrance_fee = int(d.get("entrance_fee", START_FEE))
	child_ticket = clampf(float(d.get("child_ticket", CHILD_TICKET)), 0.0, 1.0)
	senior_ticket = clampf(float(d.get("senior_ticket", SENIOR_TICKET)), 0.0, 1.0)
	visitors_total = int(d.get("visitors_total", 0))
	visitor_deaths = int(d.get("visitor_deaths", 0))
	finance_today = d.get("finance_today", {})
	finance_yesterday = d.get("finance_yesterday", {})
	last_profit = int(d.get("last_profit", 0))
	closed = bool(d.get("closed", false))
	reserve = bool(d.get("reserve", false))
	island_seed = int(d.get("seed", -1))
	peak_today = int(d.get("peak_today", 0))
	var rated: Array = d.get("rating_day", [])
	_rating_sum = float(rated[0]) if rated.size() == 2 else 0.0
	_rating_time = float(rated[1]) if rated.size() == 2 else 0.0
	history.clear()
	for row: Dictionary in d.get("history", []):
		history.append(row)
	feedback.clear()
	for f: Dictionary in d.get("feedback", []):
		feedback.append(f)
	_dino_counter = int(d.get("dino_counter", 0))
	_visitor_counter = int(d.get("visitor_counter", 0))
	type_prices = {}
	var saved: Dictionary = d.get("prices", {})
	for k: String in saved:
		type_prices[k] = int(saved[k])
	price_days = {}
	var changed: Dictionary = d.get("price_days", {})
	for k: String in changed:
		price_days[k] = int(changed[k])
	ShopItems.migrate(type_prices, price_days)
	stories = {}
	var told: Dictionary = d.get("stories", {})
	for k: String in told:
		stories[StaffStory.now(k)] = (told[k] as Array).duplicate()
	_update_rating()


## Whether the clock runs is still the node's own switch (the title and the
## loading screen turn it off with `set_process(false)`), so this stays.
func _process(_delta: float) -> void:
	pass


## The clock: the day and the night, on the tick (slot "clock", registered
## when a park is built; 2026-12-12, docs/perf/tick-rest.md).
func sim_tick(dt: float) -> void:
	if not is_processing():
		return
	peak_today = maxi(peak_today, visitors.size())
	if has_rating():
		_rating_sum += rating * dt
		_rating_time += dt
	if night_left > 0.0:
		night_left -= dt
		day_time = NIGHT_HOLD
		if night_left > 0.0:
			return
		night_left = 0.0
		day_time = 1.0
	else:
		day_time += dt / DAY_LENGTH
		if day_time >= 1.0 and has(&"nights"):
			night_left = NIGHT_LENGTH
			day_time = NIGHT_HOLD
			return
	if day_time >= 1.0:
		day_time -= 1.0
		day += 1
		_end_of_day()


## The reserve's night is on (see NIGHT_LENGTH).
func dark() -> bool:
	return night_left > 0.0


## Minutes past midnight on the clock: 06:00 to 22:00 by day, on round to
## 06:00 through a reserve's night.
func clock_minutes() -> int:
	if night_left > 0.0:
		return (22 * 60 + int((1.0 - night_left / NIGHT_LENGTH) * 8.0 * 60.0)) % (24 * 60)
	return int(day_time * 16.0 * 60.0) + 6 * 60


## A moment `at` (in days, as Game.day + Game.day_time) from a save made with
## another day length, moved so that it is as long ago in game-seconds as it was.
func day_rescale(at: float) -> float:
	var now := float(day) + day_time
	return now - (now - at) * loaded_day_length / DAY_LENGTH


## `v` if it is a live object, else null. Read a node kept in a dictionary or
## array through this before giving it a type: assigning a freed node to a
## typed variable is an error that stops the function (Godot 4).
static func live(v: Variant) -> Object:
	return v if is_instance_valid(v) else null


## Where the player sees `obj`, a node with a place or a guest: a guest by
## where he is drawn (`Visitor.shown_at`), a node by its `position`, which
## is where it is drawn whenever the player can point at it (`Eased`).
static func shown_at(obj: Object) -> Vector3:
	return (obj as Visitor).shown_at() if obj is Visitor else (obj as Node3D).position


## The game time of this frame while the tick is locked to the frame (Sim:
## --ticks, --deterministic), otherwise below 0.
var locked_dt := -1.0


## Converts a frame delta into simulation time (0 while paused), for code that
## still steps every frame. Code on the tick gets its time from `Sim`
## (scripts/sim.gd). Locked to the frame, every frame is one tick long
## whatever its real length, so a run does not depend on the frame rate.
func sim_dt(delta: float) -> float:
	return delta * speed if locked_dt < 0.0 else locked_dt


func set_speed(s: float, asleep := false) -> void:
	# A mission is played at the game's own pace (pausing is allowed, and a night's sleep still passes quickly).
	if s > 1.0 and not asleep and in_mission() and mission.locks_walk():
		s = 1.0
	speed = s
	if s > 0.0:
		_speed_before_pause = s


## Pauses the game for `who` (a dialog, the Esc menu) until `release(who)`:
## the one way anything pauses it for the player's attention (Matt,
## 2026-12-13: one implementation). Several may hold it at once.
func hold(who: Object) -> void:
	_holds = _holds.filter(func(h: Variant) -> bool: return is_instance_valid(h))
	if not _holds.has(who):
		if _holds.is_empty():
			_held_speed = speed
		_holds.append(who)
	speed = 0.0


## Lets go of `who`'s hold. When the last goes, the speed from before the
## first comes back exactly (paused before: still paused), unless the player
## set a speed meanwhile.
func release(who: Object) -> void:
	if not _holds.has(who):
		return
	_holds.erase(who)
	_holds = _holds.filter(func(h: Variant) -> bool: return is_instance_valid(h))
	if _holds.is_empty() and speed == 0.0:
		speed = _held_speed


func toggle_pause() -> void:
	if speed > 0.0:
		_speed_before_pause = speed
		speed = 0.0
	else:
		set_speed(_speed_before_pause)


# --- Money -------------------------------------------------------------------

func spend(amount: int, category := "Construction", quiet := false) -> bool:
	if not has(&"money"):
		return true   # a reserve has no money: everything is free
	if amount > 0 and amount > money:   # free things are free even in debt
		var now := Time.get_ticks_msec() / 1000.0
		if not quiet or now - _no_money_warned_at > 3.0:
			_no_money_warned_at = now
			post("Not enough money ($%d needed)." % amount, "warn")
		return false
	charge(amount, category)
	return true


## Takes money even if that puts the park in debt (upkeep, compensation).
func charge(amount: int, category: String) -> void:
	if not has(&"money"):
		return
	money -= amount
	finance_today[category] = int(finance_today.get(category, 0)) - amount


func earn(amount: int, category := "Other") -> void:
	if not has(&"money"):
		return
	money += amount
	finance_today[category] = int(finance_today.get(category, 0)) + amount


static func finance_totals(f: Dictionary) -> Vector2i:
	var income := 0
	var costs := 0
	for k: String in f:
		var v := int(f[k])
		if v >= 0:
			income += v
		else:
			costs -= v
	return Vector2i(income, costs)


## A restaurant's part of the day's meat rebate, by its upkeep (for its books).
func rebate_share(b: Building) -> int:
	if meat_rebate <= 0 or b.type != "restaurant":
		return 0
	var kitchens := 0
	for o in buildings:
		if o.type == "restaurant":
			kitchens += o.daily_upkeep()
	return roundi(float(meat_rebate) * b.daily_upkeep() / kitchens) if kitchens > 0 else 0


## What the day's shooting from the helicopter takes off the restaurants'
## upkeep: MEAT_REBATE an animal, at most all of it. Starts the count again.
func kitchen_rebate() -> int:
	meat_rebate = 0
	if livestock == null:
		return 0
	var shot: int = livestock.take_shot_today()
	if shot <= 0:
		return 0
	var kitchens := 0
	for b in buildings:
		if b.type == "restaurant":
			kitchens += b.daily_upkeep()
	meat_rebate = mini(kitchens, shot * MEAT_REBATE)
	var what := "%d goat%s and pig%s" % [shot, "" if shot == 1 else "s", "" if shot == 1 else "s"]
	if meat_rebate > 0:
		post("The %s shot from the helicopter today went to the restaurants' kitchens: $%d off their upkeep." % [what, meat_rebate], "good", true)
	else:
		post("The %s shot from the helicopter today went to waste: the park has no restaurant to take the meat." % what, "info", true)
	return meat_rebate


func _end_of_day() -> void:
	if not has(&"money"):
		# No books to close: the day's count of animals is Wildlife's.
		day_started.emit(day)
		if SaveSystem.auto_wanted():
			SaveSystem.autosave()
		return
	var upkeep := alive_dinosaurs() * DINO_UPKEEP
	var salaries := 0
	for b in buildings:
		upkeep += b.daily_upkeep()
		if staff == null or not staff.pays(b):
			salaries += int(b.data.get("salaries", 0))
	# Staff buildings' crews are paid per person employed (Staff window).
	if staff != null:
		salaries += staff.payroll()
	# Goats and pigs shot from the helicopter go to the restaurants' kitchens
	# (Matt, 2026-12-09): each takes MEAT_REBATE off the restaurants' upkeep
	# for the day, down to nothing.
	upkeep -= kitchen_rebate()
	charge(upkeep, "Upkeep")
	# Employees in the lodges pay rent (Matt, 2026-12-10).
	if staff != null and staff.rent() > 0:
		earn(staff.rent(), "Staff rent")
	if salaries > 0:
		charge(salaries, "Salaries")
	# Employees with no bed on the island come over from the mainland at
	# Staff.COMMUTE_COST a day each (Matt, 2026-12-13).
	if staff != null and staff.commute_cost() > 0:
		charge(staff.commute_cost(), "Staff transport")
	var totals := finance_totals(finance_today)
	# Operating income leaves out one-off money such as rewards and refunds.
	var income := 0
	for cat: String in INCOME_CATEGORIES:
		income += int(finance_today.get(cat, 0))
	var running := 0
	for cat: String in RUNNING_CATEGORIES:
		running -= int(finance_today.get(cat, 0))
	last_profit = income - running
	post("Day %d: income $%d, running costs $%d, operating profit $%d." % [day - 1, income, running, last_profit])
	for b in buildings:
		b.close_day()
	finance_yesterday = finance_today
	finance_today = {}
	history.append({"day": day - 1, "rating": _rating_sum / _rating_time if _rating_time > 0.0 else -1.0,
		"guests": peak_today, "profit": last_profit, "money": money, "fee": entrance_fee})
	while history.size() > HISTORY_DAYS:
		history.pop_front()
	peak_today = visitors.size()
	_rating_sum = 0.0
	_rating_time = 0.0
	if money < 0:
		post("The park is in debt!", "alert")
	day_started.emit(day)
	if SaveSystem.auto_wanted():
		SaveSystem.autosave()


## Closes the park to new guests and sends the day guests home, or opens it
## again. Closing costs the day's remaining ticket sales and a little of the
## rating of those sent home early; it is for when staying open would cost more.
func set_closed(on: bool) -> void:
	if closed == on:
		return
	if not on and plot != null and plot.shut():
		post(Plot.SHUT_TEXT, "warn")
		return
	closed = on
	if on:
		post("The park is closed. No new guests are let in, and the day guests are making for the gate. Guests staying at a resort remain.", "warn")
	else:
		post("The park is open again.", "good")


# --- Messages and selection --------------------------------------------------

## Every message of this session, oldest first (the Notifications window):
## {"text", "kind", "day", "time" (day_time), "minor", "from", "icon" (an adviser's Portrait kind or "")}. Not saved.
var notices: Array[Dictionary] = []
const NOTICES_KEPT := 200


## A message for the player. A `minor` one is something the staff are already
## dealing with (or have dealt with): it is only written to `notices`, with no
## pop-up and no sound.
func post(text: String, kind := "info", minor := false) -> void:
	_note(text, kind, minor, "")
	if not minor:
		message_posted.emit(text, kind)
	print("[%s] %s" % [kind, text])


func _note(text: String, kind: String, minor: bool, from: String, icon := "") -> void:
	notices.append({"text": text, "kind": kind, "day": day, "time": day_time, "minor": minor, "from": from, "icon": icon})
	if notices.size() > NOTICES_KEPT:
		notices.pop_front()


## A message with buttons. `msg`: "text", "kind" (as post), optional "title",
## "from" (who says it: shown with their icon), "icon" (IconButton kind),
## "actions" ([[label, Callable, tooltip], ...]; a button closes the message)
## and "alive" (a Callable returning false once the message no longer applies).
func post_actions(msg: Dictionary) -> void:
	var said := String(msg.get("text", ""))
	if msg.has("title"):
		said = String(msg["title"]) + ". " + said
	_note(said, String(msg.get("kind", "info")), false, String(msg.get("from", "")), String(msg.get("icon", "")))
	action_message_posted.emit(msg)
	print("[%s] %s%s" % [msg.get("kind", "info"), (String(msg["title"]) + ": ") if msg.has("title") else "", msg.get("text", "")])


func select(obj: Object) -> void:
	selected = obj
	selection_changed.emit(obj)


func next_dino_number() -> int:
	_dino_counter += 1
	return _dino_counter


func next_visitor_number() -> int:
	_visitor_counter += 1
	return _visitor_counter


## Guests on a day visit: resort guests have rooms and don't take up day-ticket places.
func day_visitors() -> int:
	var n := 0
	for v in visitors:
		if not v.staying:
			n += 1
	return n


func alive_dinosaurs() -> int:
	var n := 0
	for d in dinosaurs:
		if not d.dead:
			n += 1
	return n


## The species alive in the park; `exhibited`: only those with an animal in
## its exhibit (a loose one draws nobody, ParkSim.report, and wins no goal).
## The species alive in the park; `exhibited`: only those guests can see in
## an exhibit (not loose, not in a holding pen, `Exhibit.on_display`).
func species_on_show(exhibited := false) -> Dictionary:
	var out := {}
	for d in dinosaurs:
		if not d.dead and not (exhibited and (d.loose or d.pen_hidden)):
			out[d.species] = true
	return out


func count_buildings_of_type(type: String) -> int:
	var n := 0
	for b in buildings:
		if b.type == type:
			n += 1
	return n


func count_buildings(kind: String) -> int:
	var n := 0
	for b in buildings:
		if b.data.get("kind", "") == kind:
			n += 1
	return n


# --- Guest feedback ----------------------------------------------------------

func has_rating() -> bool:
	return not feedback.is_empty()


## The one rule for a rating reached (Matt, 2026-12-13): `stars` or more,
## rated by at least `raters` guests on their way out. Goals, exercises and
## achievements each ask it with their own figures.
func rating_counts(stars: float, raters: int) -> bool:
	return feedback.size() >= maxi(1, raters) and rating >= stars


func thought_text(key: String) -> String:
	if key.begins_with("saw:"):
		var sp := key.substr(4)
		return "Loved seeing the %s" % SPECIES[sp]["name"] if SPECIES.has(sp) else "Loved the dinosaurs"
	return THOUGHTS[key][0] if THOUGHTS.has(key) else key


func thought_is_good(key: String) -> bool:
	if key.begins_with("saw:"):
		return true
	return THOUGHTS[key][1] if THOUGHTS.has(key) else true


## `taste`: what the guest came for (Taste), "" for none; kept as "t" only
## when there is one (older saves have none).
func record_feedback(happiness: float, parts: Dictionary, thoughts: Array, taste := "") -> void:
	var f := {"h": clampf(happiness, 0.0, 1.0), "parts": parts, "thoughts": thoughts}
	if taste != "":
		f["t"] = taste
	feedback.append(f)
	while feedback.size() > 100:
		feedback.pop_front()
	_update_rating()


func _update_rating() -> void:
	if feedback.is_empty():
		rating = 0.0
		return
	var total := 0.0
	var n := mini(50, feedback.size())
	for i in range(feedback.size() - n, feedback.size()):
		total += float(feedback[i]["h"])
	rating = total / n * 5.0


## {"count", "parts": {name: avg}, "thoughts": [[key, fraction], ...] most
## common first, "tastes": {taste: [guests, average happiness]} for the
## guests who had one (Taste)}
func feedback_summary() -> Dictionary:
	var parts := {}
	for p in PARTS:
		parts[p] = 0.0
	var counts := {}
	var tastes := {}
	var n := feedback.size()
	for f in feedback:
		var fp: Dictionary = f["parts"]
		for p in PARTS:
			parts[p] += float(fp.get(p, 0.0))
		for t: String in f["thoughts"]:
			counts[t] = int(counts.get(t, 0)) + 1
		var taste := String(f.get("t", ""))
		if taste != "":
			var row: Array = tastes.get(taste, [0, 0.0])
			tastes[taste] = [int(row[0]) + 1, float(row[1]) + float(f["h"])]
	for taste: String in tastes:
		var row: Array = tastes[taste]
		tastes[taste] = [int(row[0]), float(row[1]) / maxf(1.0, int(row[0]))]
	var list: Array = []
	for k: String in counts:
		list.append([k, float(counts[k]) / maxf(1.0, n)])
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	for p in PARTS:
		parts[p] = parts[p] / maxf(1.0, n)
	return {"count": n, "parts": parts, "thoughts": list, "tastes": tastes}


## How many of the last guests gave 1, 2, 3, 4 and 5 stars (rounded).
func star_counts() -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0, 0]
	var n := mini(50, feedback.size())
	for i in range(feedback.size() - n, feedback.size()):
		out[clampi(roundi(float(feedback[i]["h"]) * 5.0), 1, 5) - 1] += 1
	return out


## Roughly what watching a kill costs a nature lover or family visitor, in
## stars (Taste.KILL_UPSET and KILL_CAP on the Dinosaurs part).
const KILL_STARS := 0.75
## A taste is a problem when its guests give at least TASTE_GAP stars fewer
## than the rest, and it is at least TASTE_SHARE of those asked.
const TASTE_GAP := 0.3
const TASTE_SHARE := 0.1
const TASTE_FIX := {
	"thrill": "They come for carnivores, hunts and the big views. Run paths past the carnivore exhibits and add a Viewing Tower, the Dome or a Balloon Ride.",
	"nature": "They come for herbivores, herds and gardens. Run paths past the herbivore exhibits, plant gardens and sculptures along the paths and keep the verges mown.",
	"family": "They come for a fun day out. Build play areas, food, drinks and a Souvenir Shop near the busy paths. Baby dinosaurs please them most.",
	"learner": "They come to learn. Show as many species as you can and build a Fossil Museum and a Safari Tour.",
}


## Tastes whose guests rate the park well below the rest:
## [[stars lost on the rating, what to do], ...].
func _taste_advice(s: Dictionary) -> Array:
	var out: Array = []
	var tastes: Dictionary = s.get("tastes", {})
	var asked := 0
	var total := 0.0
	for t: String in tastes:
		asked += int(tastes[t][0])
		total += int(tastes[t][0]) * float(tastes[t][1])
	if asked < 10:
		return out
	for t: String in Taste.KINDS:
		if not tastes.has(t):
			continue
		var n := int(tastes[t][0])
		var share := float(n) / asked
		var rest_n := asked - n
		if share < TASTE_SHARE or rest_n <= 0:
			continue
		var stars := float(tastes[t][1]) * 5.0
		var rest := (total - n * float(tastes[t][1])) / rest_n * 5.0
		if rest - stars < TASTE_GAP:
			continue
		out.append([(rest - stars) * share, "%s: %d%% of guests gave %.1f stars, the rest %.1f. %s" % [Taste.many(t), roundi(share * 100.0), stars, rest, TASTE_FIX[t]]])
	return out


## Where the park is losing stars, worst first: [[stars lost, what to do], ...].
## Stars lost are against the best a part can score, averaged over recent guests.
func rating_advice() -> Array:
	var out: Array = []
	var s := feedback_summary()
	if int(s["count"]) == 0:
		return out
	var parts: Dictionary = s["parts"]
	var said := {}
	for t: Array in s["thoughts"]:
		said[t[0]] = float(t[1])
	var pct := func(key: String) -> int: return roundi(float(said.get(key, 0.0)) * 100.0)
	var lost := (DINO_HAPPINESS - float(parts["Dinosaurs"])) * 5.0
	if lost > 0.2:
		var e := roundi(float(parts["Dinosaurs"]) / DINO_HAPPINESS * 100.0)
		out.append([lost, "Dinosaurs: the average guest left %d%% thrilled. Excitement builds only within 40 m of a dinosaur, faster the closer and more impressive it is. Run paths along the enclosures and add Viewing Platforms (they double it). One species thrills a guest only about halfway. Each further species raises that, up to four." % e])
		if int(pct.call("hidden_dino")) >= 5:
			out.append([lost * 0.6, "Dinosaurs: %d%% of guests could hardly see the animals. Trees and hills between a path and an animal hide it. Each 2 m of trees in the way takes about a fifth of the view. Keep cover at the back of the exhibit, thin it by the path, put food and water where the path looks in, or build a Viewing Tower, which sees over the treetops." % pct.call("hidden_dino")])
		if int(pct.call("unhappy_dino")) >= 5:
			out.append([lost * 0.4, "Dinosaurs: %d%% of guests noticed an animal that looked miserable, and enjoyed it less. Select it to see what it lacks (room, company, trees, water)." % pct.call("unhappy_dino")])
	lost = (AMENITY_HAPPINESS - float(parts["Amenities"])) * 5.0
	if lost > 0.2:
		var wants: Array[String] = []
		for pair: Array in [["no_food", "food"], ["no_drink", "drinks"], ["no_restroom", "restrooms"], ["no_seat", "somewhere to sit"], ["broken", "working buildings (something was broken down)"]]:
			if int(pct.call(pair[0])) >= 5:
				wants.append("%s (%d%% of guests)" % [pair[1], pct.call(pair[0])])
		var far: Array[String] = []
		for pair: Array in [["far_food", "food"], ["far_drink", "drinks"], ["far_restroom", "restrooms"], ["far_seat", "seats"]]:
			if int(pct.call(pair[0])) >= 5:
				far.append("%s (%d%%)" % [pair[1], pct.call(pair[0])])
		if not far.is_empty():
			out.append([lost if wants.is_empty() else lost * 0.5, "Amenities: these were too far for guests who needed them: %s. A guest covers only a few hundred meters a day. Put food, drink, seats and a restroom every 60-80 m of path." % ", ".join(far)])
			lost *= 0.5
			if wants.is_empty():
				lost = 0.0
		if lost <= 0.0:
			pass
		elif wants.is_empty():
			out.append([lost, "Amenities: nobody went without, but each thing a guest enjoys adds a little (a meal, a drink, a souvenir, a safari tour, each kind of garden or sculpture). Offer more kinds, close to where guests already walk."])
		else:
			out.append([lost, "Amenities: guests couldn't find %s. Build more, nearer the busy paths. A guest in need walks to the nearest one." % ", ".join(wants)])
	lost = (VALUE_HAPPINESS - float(parts["Value"])) * 5.0
	if lost > 0.2:
		var pricey: Array[String] = []
		for key: String in ["pricey_food", "pricey_drink", "pricey_souvenir", "pricey_tour", "pricey_museum", "pricey_room"]:
			if int(pct.call(key)) >= 5:
				pricey.append(String(THOUGHTS[key][0]).to_lower())
		var text := "Value: "
		if int(pct.call("expensive")) >= 10:
			text += "%d%% thought the $%d ticket was poor value for the visit. A higher ticket brings fewer guests. It only nicks the rating when the price is well above what they got. " % [pct.call("expensive"), entrance_fee]
		elif pricey.is_empty():
			text += "the $%d ticket sets how many guests come. Guests who paid do not mark the park down for the price itself. " % entrance_fee
		if not pricey.is_empty():
			text += "Complaints: %s. A price well over fair puts guests off buying and nicks the rating a little. Prices are set in the Park panel." % ", ".join(pricey)
		out.append([lost, text.strip_edges()])
	if int(pct.call("kill_upset")) >= 3:
		out.append([KILL_STARS * float(said.get("kill_upset", 0.0)), "Dinosaurs: %d%% of guests watched a dinosaur being killed and enjoyed the animals less after. Those were nature lovers and families. Thrill-seekers loved it. Keep prey out of carnivore exhibits that guests can see into, and put spare animals where the paths do not look in." % pct.call("kill_upset")])
	out.append_array(_taste_advice(s))
	if int(pct.call("rowdy_guest")) >= 3:
		out.append([ROWDY_PENALTY * 5.0 * float(said.get("rowdy_guest", 0.0)), "Safety: %d%% of guests were near a guest who made a scene that security did not reach in time. Build a Security Post within 240 m of your restaurants and the hotel, and keep it staffed." % pct.call("rowdy_guest")])
	if int(pct.call("launch_flop")) >= 5:
		out.append([LAUNCH_FLOP_PENALTY * 5.0 * float(said.get("launch_flop", 0.0)), "Value: %d%% of guests came for a launch that wasn't ready. Announce a launch only when the animal or attraction will be there by that morning (Marketing)." % pct.call("launch_flop")])
	if int(pct.call("sent_home")) >= 5:
		out.append([CLOSED_PENALTY * 5.0 * float(said.get("sent_home", 0.0)), "Value: %d%% of guests were sent home early when the park closed and felt short-changed. Close the park only for a dangerous animal loose among the guests, and reopen as soon as it is safe." % pct.call("sent_home")])
	lost = -float(parts["Safety"]) * 5.0
	if lost > 0.1:
		var bits: Array[String] = []
		if int(pct.call("escape")) > 0:
			bits.append("%d%% were frightened by an escaped dinosaur (stronger fences, a Ranger Station, a Security Post)" % pct.call("escape"))
		if int(pct.call("dead_dino")) > 0:
			bits.append("%d%% saw a dead dinosaur (carcasses lie for most of a day: keep animals fed, watered and apart from predators)" % pct.call("dead_dino"))
		if int(pct.call("sick_dino")) > 0:
			bits.append("%d%% saw a sick dinosaur (rangers treat them)" % pct.call("sick_dino"))
		if int(pct.call("death")) > 0:
			bits.append("A guest was killed")
		if int(pct.call("no_help")) + int(pct.call("no_medic")) > 0:
			bits.append("%d%% were taken ill, or saw a guest collapse, and no first aid came in time (build a First Aid Clinic within about 180 m of where guests walk, or a Helipad, whose helicopter reaches anywhere)" % (int(pct.call("no_help")) + int(pct.call("no_medic"))))
		# (A scene security did not reach has its own line above.)
		if not bits.is_empty():
			out.append([lost, "Safety: %s." % ". ".join(bits)])
	lost = -float(parts["Weather"]) * 5.0
	if lost > 0.1:
		out.append([lost, "Weather: %d%% got soaked in a storm. Guests within about 20 m of a Storm Shelter, Restaurant or Resort stay dry." % pct.call("storm")])
	lost = -float(parts["Crowding"]) * 5.0
	if lost > 0.1:
		out.append([lost, "Crowding: there are %.1f guests per path tile right now, and guests mind above %.1f. Lay more paths, or widen the busy ones." % [crowding, CROWD_START]])
	lost = -float(parts["Cleanliness"]) * 5.0
	if lost > 0.1:
		out.append([lost, "Cleanliness: %d%% complained about litter. Litter builds up only when there are too few cleaners for the guests. Rehire any cleaners laid off (Staff window) or build another Cleaning Hut." % pct.call("dirty")])
	lost = -float(parts.get("Scenery", 0.0)) * 5.0
	if lost > 0.1:
		var bits: Array[String] = []
		if int(pct.call("overgrown")) > 0:
			bits.append("%d%% found the grass by the paths overgrown" % pct.call("overgrown"))
		if int(pct.call("neglected_garden")) > 0:
			bits.append("%d%% thought the gardens looked neglected" % pct.call("neglected_garden"))
		var fix := "Build a Landscaping Shed: its landscapers mow beside the paths and tend gardens within 80 m of it. Where they can't keep up, build another (or employ more in the Staff window)."
		if int(pct.call("wild_pests")) > 0:
			var pests := "%d%% were bothered by goats and pigs crowding around them. A few near the paths please guests. Herds do not. Thin them from the helicopter (%s arms its gun), have rangers catch them for the carnivores (select one), and switch off Livestock Feeders that stand outside an enclosure." % [pct.call("wild_pests"), Keys.short("gun")]
			if bits.is_empty():
				bits.append(pests.trim_suffix("."))
				fix = ""
			else:
				fix += " Also, " + pests
		out.append([lost, ("Scenery: %s. %s" % [" and ".join(bits) if not bits.is_empty() else "grass grows back over about two days", fix]).strip_edges()])
	out.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	return out


func visitor_left(v: Visitor) -> void:
	record_feedback(v.happiness, v.parts.duplicate(), v.thoughts.keys(), v.taste)
	visitors.erase(v)
	if selected == v:
		select(null)


func visitor_killed(v: Visitor) -> void:
	visitor_deaths += 1
	for i in 4:
		record_feedback(0.0, {"Safety": -BASE_HAPPINESS}, ["death"])
	visitors.erase(v)
	if selected == v:
		select(null)
	charge(DEATH_COMPENSATION, "Compensation")
	post("A guest was killed! Compensation paid: $%d." % DEATH_COMPENSATION, "alert")

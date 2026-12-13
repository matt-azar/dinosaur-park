class_name NpcProfile
extends RefCounted
## A fictional person's casting stays with them on foot, in a ride and in conversation.
## Keep census race and family origin separate throughout casting.

enum Race { WHITE, BLACK, NATIVE, ASIAN_PACIFIC, OTHER }
enum Origin { NON_HISPANIC, MEXICAN, PUERTO_RICAN, CUBAN, OTHER_HISPANIC }
const RACES := 5

class Background:
	var race: Race
	var origin: Origin

	func _init(r: Race, o := Origin.NON_HISPANIC) -> void:
		race = r
		origin = o

	func census_bin() -> int:
		return int(race) + (RACES if origin != Origin.NON_HISPANIC else 0)


## 1980 Census, PC80-S1-7, table 4, United States. Non-Hispanic row, then Hispanic row.
## https://assets.nhgis.org/original-data/modern-census/1980PL_80-S1-7.pdf#page=14
const POPULATION := [180256366, 26104173, 1325655, 3334429, 916509,
		8115256, 390852, 94745, 166010, 5841810]
const TOTAL := 226545805
## Same report, table 1. These national origins can occur in every race row.
const HISPANIC_ORIGINS := [8740439, 2013945, 803226, 3051063]
## April 1980 resident counts in thousands, P25-1095, table 1 (under 18, 18–64, 65+).
## https://www2.census.gov/library/publications/1993/demographics/P25-1095.pdf#page=49
const CHILD_SHARE := 63753.0 / 226546.0
const SENIOR_SHARE := 25549.0 / 226546.0
const MALE_SHARE := {"Child": 32567.0 / 63753.0, "Adult": 67154.0 / 137244.0, "Senior": 10332.0 / 25549.0}
## Art-direction weights over the shared light-to-dark palette. Each row spans
## several tones. The census's residual category can use the entire palette.
const TONES := [
	[43, 39, 14, 3, 1, 0], [1, 3, 13, 31, 36, 16], [4, 16, 36, 31, 11, 2],
	[11, 34, 34, 15, 5, 1], [13, 20, 24, 22, 15, 6],
]
const HISPANIC_WHITE_TONES := [15, 33, 34, 14, 4, 0]
const HAIR := [
	[15, 31, 27, 6, 16, 5], [65, 26, 6, 2, 1, 0], [62, 28, 7, 1, 2, 0],
	[66, 24, 7, 1, 2, 0], [37, 33, 18, 4, 6, 2],
]
const MEN := ["James", "John", "Robert", "Michael", "David", "William", "Richard", "Joseph",
		"Thomas", "Charles", "Daniel", "Anthony", "Paul", "Mark", "Kenneth", "Edward", "Brian", "Kevin",
		"George", "Frank", "Samuel", "Louis", "Arthur", "Raymond", "Henry", "Alan", "Victor", "Peter"]
const WOMEN := ["Mary", "Patricia", "Linda", "Barbara", "Elizabeth", "Jennifer", "Susan", "Margaret",
		"Dorothy", "Nancy", "Carol", "Deborah", "Helen", "Sandra", "Sharon", "Donna", "Cynthia", "Laura",
		"Ruth", "Alice", "Diane", "Jean", "Irene", "Teresa", "Grace", "Anna", "Rosa", "Julie"]
const SPANISH_MEN := ["José", "Antonio", "Juan", "Manuel", "Carlos", "Luis", "Jorge", "Miguel", "Raúl", "Rafael"]
const SPANISH_WOMEN := ["María", "Carmen", "Ana", "Elena", "Isabel", "Luisa", "Gloria", "Yolanda", "Alicia", "Marta"]
const SHARED_NAMES := ["Smith", "Johnson", "Williams", "Brown", "Jones", "Miller", "Davis", "Wilson",
		"Anderson", "Taylor", "Martin", "Lee", "Harris", "Clark", "Lewis", "Walker", "Hall", "Young",
		"Moore", "Allen", "Scott", "Ward", "Green", "Hill"]
const EUROPEAN_NAMES := ["Murphy", "O'Brien", "Walsh", "Schmidt", "Fischer", "Larson", "Jensen",
		"Rossi", "Romano", "Moreau", "Dubois", "Kowalski", "Novak", "Levine", "Cohen", "Byrne"]
const ASIAN_PACIFIC_NAMES := ["Wong", "Chen", "Lee", "Kim", "Park", "Tanaka", "Yamamoto", "Ito",
		"Santos", "Reyes", "Nguyen", "Tran", "Patel", "Shah", "Kealoha", "Lau"]
const SPANISH_NAMES := ["Garcia", "Rodriguez", "Martinez", "Hernandez", "Lopez", "Gonzalez",
		"Perez", "Sanchez", "Ramirez", "Cruz", "Torres", "Rivera", "Flores", "Ortiz", "Morales", "Reyes"]

var background: Background
var variant: int
var look: Vector4i
var first_name: String
var speaker: int
var height: float
var frame: float
var male: bool:
	get: return Person.TYPES[variant].build == "m"


## Where the dice come from. Null (the default) is the global generator, as
## for staff and everyone else; guest code sets the guests' own generator
## (`Visitor.rng`) around a guest's casting and puts back what was there, so
## that a park's guests are the same at any frame rate (docs/perf/guests.md).
## With null every roll is the very call it always was.
static var source: RandomNumberGenerator = null


static func _f() -> float:
	return source.randf() if source != null else randf()


static func _f_range(a: float, b: float) -> float:
	return source.randf_range(a, b) if source != null else randf_range(a, b)


static func _i_range(a: int, b: int) -> int:
	return source.randi_range(a, b) if source != null else randi_range(a, b)


static func _pick(list: Array) -> Variant:
	return list[source.randi() % list.size()] if source != null else list.pick_random()


static func weighted(weights: Array, total: int) -> int:
	var ticket := _i_range(0, total - 1)
	for i in weights.size():
		ticket -= int(weights[i])
		if ticket < 0:
			return i
	return weights.size() - 1


static func roll_background() -> Background:
	var row := weighted(POPULATION, TOTAL)
	var origin := Origin.NON_HISPANIC
	if row >= RACES:
		origin = (1 + weighted(HISPANIC_ORIGINS, 14608673)) as Origin
	return Background.new((row % RACES) as Race, origin)


static func roll_age() -> String:
	var roll := _f()
	if roll < CHILD_SHARE:
		return "Child"
	return "Senior" if roll < CHILD_SHARE + SENIOR_SHARE else "Adult"


static func surname(group: Background) -> String:
	var pool := SHARED_NAMES
	if _f() < 0.75:
		if group.origin != Origin.NON_HISPANIC:
			pool = SPANISH_NAMES
		elif group.race == Race.ASIAN_PACIFIC:
			pool = ASIAN_PACIFIC_NAMES
		elif group.race == Race.WHITE and _f() < 0.45:
			pool = EUROPEAN_NAMES
	return _pick(pool)


static func guest(age: String, sex: String, group: Background = null) -> NpcProfile:
	if sex.is_empty():
		sex = "m" if _f() < MALE_SHARE[age] else "f"
	var types := Person.types_for(age, sex)
	return NpcProfile.new(_pick(types), group)


## `plain`: no dice at all (the caller chooses everything itself, as Interior.cast does from its own seed).
func _init(type: int, group: Background = null, plain := false) -> void:
	variant = type
	if plain:
		background = group if group != null else Background.new(Race.WHITE)
		look = Vector4i.ZERO
		first_name = ""
		speaker = 0
		height = 1.0
		frame = 1.0
		return
	background = group if group != null else roll_background()
	var race := background.race
	var tones: Array = HISPANIC_WHITE_TONES if race == Race.WHITE and background.origin != Origin.NON_HISPANIC else TONES[race]
	var hair := weighted(HAIR[race], 100)
	var age: String = Person.TYPES[type].age
	var spread := 0.18 if age == "Child" else 0.07
	height = 1.0 + _f_range(-spread, spread)
	frame = _f_range(0.92, 1.08)
	if age == "Senior" and _f() < 0.82:
		hair = _i_range(Person.HAIR_GRAY, Person.HAIRS.size() - 1)
	elif age in ["Adult", "Staff"] and _f() < 0.08:
		hair = Person.HAIR_GRAY
	look = Vector4i(_i_range(0, Person.GUEST_SHIRTS - 1), _i_range(0, Person.PANTS.size() - 1),
			weighted(tones, 100), hair)
	var names := MEN if male else WOMEN
	if background.origin != Origin.NON_HISPANIC and _f() < 0.45:
		names = SPANISH_MEN if male else SPANISH_WOMEN
	first_name = _pick(names)
	speaker = source.randi() if source != null else randi()

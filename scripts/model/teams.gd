class_name Teams
extends RefCounted
## The 32 teams, numbered 1..32 in division order.

const COUNT := 32

static var _teams: Array[Team] = []


static func get_team(index: int) -> Team:
	if _teams.is_empty():
		_build()
	return _teams[index - 1]


static func _add(n: String, a: String, c1: Color, c2: Color) -> void:
	_teams.append(Team.new(n, a, c1, c2))


static func _build() -> void:
	# AC North
	_add("Crabbers", "BAL", Color8(26, 25, 95), Color8(158, 124, 12))
	_add("Riverkings", "CIN", Color8(251, 79, 20), Color8(0, 0, 0))
	_add("Ironmen", "CLE", Color8(49, 29, 0), Color8(255, 60, 0))
	_add("Forge", "PIT", Color8(255, 182, 18), Color8(0, 0, 0))
	# AC East
	_add("Whiteout", "BUF", Color8(0, 51, 141), Color8(198, 12, 48))
	_add("Mantas", "MIA", Color8(0, 142, 151), Color8(252, 76, 2))
	_add("Lobstermen", "NE", Color8(0, 34, 68), Color8(198, 12, 48))
	_add("Skyliners", "NYJ", Color8(18, 87, 64), Color8(255, 255, 255))
	# AC South
	_add("Wildcatters", "HOU", Color8(3, 32, 47), Color8(167, 25, 48))
	_add("Checkers", "IND", Color8(0, 44, 95), Color8(255, 255, 255))
	_add("Barracudas", "JAX", Color8(0, 103, 120), Color8(215, 162, 42))
	_add("Moonshiners", "TEN", Color8(12, 35, 64), Color8(75, 146, 219))
	# AC West
	_add("Peaks", "DEN", Color8(251, 79, 20), Color8(0, 34, 68))
	_add("Smoke", "KC", Color8(227, 24, 55), Color8(255, 182, 18))
	_add("Jackpots", "LV", Color8(0, 0, 0), Color8(165, 172, 175))
	_add("Surf", "LAC", Color8(0, 128, 198), Color8(255, 194, 14))
	# NC East
	_add("Wranglers", "DAL", Color8(0, 34, 68), Color8(134, 147, 151))
	_add("Monarchs", "NYG", Color8(1, 35, 82), Color8(163, 13, 45))
	_add("Liberty", "PHI", Color8(0, 76, 84), Color8(165, 172, 175))
	_add("Sentinels", "WAS", Color8(90, 20, 20), Color8(255, 182, 18))
	# NC North
	_add("Gale", "CHI", Color8(11, 22, 42), Color8(200, 56, 3))
	_add("Motors", "DET", Color8(0, 118, 182), Color8(176, 183, 188))
	_add("Northmen", "GB", Color8(24, 48, 40), Color8(255, 182, 18))
	_add("Wolves", "MIN", Color8(79, 38, 131), Color8(255, 198, 47))
	# NC South
	_add("Firebirds", "ATL", Color8(167, 25, 48), Color8(0, 0, 0))
	_add("Kingfishers", "CAR", Color8(0, 133, 202), Color8(16, 24, 32))
	_add("Krewe", "NO", Color8(211, 188, 141), Color8(0, 0, 0))
	_add("Corsairs", "TB", Color8(213, 10, 10), Color8(52, 48, 44))
	# NC West
	_add("Prospectors", "SF", Color8(170, 0, 0), Color8(173, 153, 93))
	_add("Scorpions", "ARI", Color8(155, 35, 63), Color8(0, 0, 0))
	_add("Comets", "LAR", Color8(0, 53, 148), Color8(255, 209, 0))
	_add("Orcas", "SEA", Color8(0, 34, 68), Color8(105, 190, 40))


## City and founding year (used on the coin toss coin).
const CITY := {
	"Crabbers": "Baltimore", "Riverkings": "Cincinnati", "Ironmen": "Cleveland", "Forge": "Pittsburgh",
	"Whiteout": "Buffalo", "Mantas": "Miami", "Lobstermen": "New England", "Skyliners": "New York",
	"Wildcatters": "Houston", "Checkers": "Indianapolis", "Barracudas": "Jacksonville", "Moonshiners": "Tennessee",
	"Peaks": "Denver", "Smoke": "Kansas City", "Jackpots": "Las Vegas", "Surf": "Los Angeles",
	"Wranglers": "Dallas", "Monarchs": "New York", "Liberty": "Philadelphia", "Sentinels": "Washington",
	"Gale": "Chicago", "Motors": "Detroit", "Northmen": "Green Bay", "Wolves": "Minnesota",
	"Firebirds": "Atlanta", "Kingfishers": "Carolina", "Krewe": "New Orleans", "Corsairs": "Tampa Bay",
	"Prospectors": "San Francisco", "Scorpions": "Arizona", "Comets": "Los Angeles", "Orcas": "Seattle",
}

const FOUNDED := {
	"Crabbers": 1996, "Riverkings": 1968, "Ironmen": 1946, "Forge": 1933, "Whiteout": 1960, "Mantas": 1966,
	"Lobstermen": 1960, "Skyliners": 1960, "Wildcatters": 2002, "Checkers": 1953, "Barracudas": 1995, "Moonshiners": 1960,
	"Peaks": 1960, "Smoke": 1960, "Jackpots": 1960, "Surf": 1960, "Wranglers": 1960, "Monarchs": 1925,
	"Liberty": 1933, "Sentinels": 1932, "Gale": 1920, "Motors": 1930, "Northmen": 1919, "Wolves": 1961,
	"Firebirds": 1966, "Kingfishers": 1995, "Krewe": 1967, "Corsairs": 1976, "Prospectors": 1946, "Scorpions": 1920,
	"Comets": 1937, "Orcas": 1976,
}


static func founded(t: Team) -> int:
	if t.abbr in ["AC", "NC"]:
		return 1970
	return FOUNDED.get(t.name, 0)


static var _all_stars := {}


## The All-Star Game all-star teams: "AC" or "NC".
static func all_star(conf: String) -> Team:
	if not _all_stars.has(conf):
		if conf == "AC":
			_all_stars[conf] = Team.new("AC", "AC", Color8(200, 16, 46), Color8(255, 255, 255))
		else:
			_all_stars[conf] = Team.new("NC", "NC", Color8(1, 51, 105), Color8(255, 255, 255))
	return _all_stars[conf]


## The team with this abbreviation (the All-Star Game's "AC" / "NC" too), or null.
static func by_abbr(abbr: String) -> Team:
	if abbr == "AC" or abbr == "NC":
		return all_star(abbr)
	for i in range(1, COUNT + 1):
		if get_team(i).abbr == abbr:
			return get_team(i)
	return null


## Home stadium and location.
const STADIUM := {
	"BAL": ["INNER HARBOR STADIUM", "BALTIMORE, MD"],
	"CIN": ["RIVERFRONT FIELD", "CINCINNATI, OH"],
	"CLE": ["LAKESHORE STADIUM", "CLEVELAND, OH"],
	"PIT": ["THREE RIVERS FIELD", "PITTSBURGH, PA"],
	"BUF": ["SNOWBELT STADIUM", "ORCHARD PARK, NY"],
	"MIA": ["BISCAYNE BOWL", "MIAMI GARDENS, FL"],
	"NE": ["HARBORVIEW FIELD", "FOXBOROUGH, MA"],
	"NYJ": ["MEADOWLANDS DOME", "EAST RUTHERFORD, NJ"],
	"HOU": ["GULF COAST DOME", "HOUSTON, TX"],
	"IND": ["CROSSROADS DOME", "INDIANAPOLIS, IN"],
	"JAX": ["ST. JOHNS STADIUM", "JACKSONVILLE, FL"],
	"TEN": ["CUMBERLAND FIELD", "NASHVILLE, TN"],
	"DEN": ["SUMMIT FIELD", "DENVER, CO"],
	"KC": ["PITMASTER STADIUM", "KANSAS CITY, MO"],
	"LV": ["DESERT DOME", "LAS VEGAS, NV"],
	"LAC": ["PACIFIC COAST STADIUM", "INGLEWOOD, CA"],
	"DAL": ["LONE STAR DOME", "ARLINGTON, TX"],
	"NYG": ["MEADOWLANDS DOME", "EAST RUTHERFORD, NJ"],
	"PHI": ["INDEPENDENCE FIELD", "PHILADELPHIA, PA"],
	"WAS": ["CAPITAL STADIUM", "LANDOVER, MD"],
	"CHI": ["LAKEFRONT FIELD", "CHICAGO, IL"],
	"DET": ["ASSEMBLY LINE DOME", "DETROIT, MI"],
	"GB": ["FROZEN TUNDRA PARK", "GREEN BAY, WI"],
	"MIN": ["NORTH STAR DOME", "MINNEAPOLIS, MN"],
	"ATL": ["PEACHTREE DOME", "ATLANTA, GA"],
	"CAR": ["PIEDMONT STADIUM", "CHARLOTTE, NC"],
	"NO": ["BAYOU DOME", "NEW ORLEANS, LA"],
	"TB": ["GULFSIDE STADIUM", "TAMPA, FL"],
	"SF": ["GOLD RUSH FIELD", "SANTA CLARA, CA"],
	"ARI": ["SONORAN DOME", "GLENDALE, AZ"],
	"LAR": ["PACIFIC COAST STADIUM", "INGLEWOOD, CA"],
	"SEA": ["PUGET SOUND FIELD", "SEATTLE, WA"],
	"AC": ["DESERT DOME", "LAS VEGAS, NV"], "NC": ["DESERT DOME", "LAS VEGAS, NV"],
}


## "KANSAS CITY" ("" for the All-Star Game teams).
static func city(t: Team) -> String:
	return str(CITY.get(t.name, "")).to_upper()


## "KANSAS CITY CHIEFS"
static func full_name(t: Team) -> String:
	if t.abbr == "AC":
		return "AMERICAN CONFERENCE"
	if t.abbr == "NC":
		return "NATIONAL CONFERENCE"
	var c: String = CITY.get(t.name, "")
	return (t.name if c.is_empty() else c + " " + t.name).to_upper()

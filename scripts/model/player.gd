class_name Player
extends RefCounted
## One player: console-style ratings, plus his game stats.

var name: String
## Game position group (QB RB FB WR TE OL DE DT LB CB FS SS K P).
var position: String
## detailed position (HB, LT, LEDG, MIKE, ...).
var mpos := ""
var number := 0
var age := 0
var height := 0
var weight := 0
var years_pro := 0
var archetype := ""
var ovr := 0
## console attributes by code (SPD, THP, CTH, PBK, ...). See RATING_NAMES.
var attr := {}
## Franchise injury ("" = healthy) and games still to miss (99 = the rest of the season).
var injury := ""
var inj_weeks := 0

const RATING_NAMES := {
	"OVR": "Overall", "SPD": "Speed", "ACC": "Acceleration", "AGI": "Agility", "COD": "Change of Direction",
	"STR": "Strength", "AWR": "Awareness", "JMP": "Jumping", "STA": "Stamina", "INJ": "Injury", "TGH": "Toughness",
	"THP": "Throw Power", "SAC": "Short Accuracy", "MAC": "Medium Accuracy", "DAC": "Deep Accuracy",
	"TOR": "Throw on the Run", "TUP": "Throw Under Pressure", "PAC": "Play Action", "BSK": "Break Sack",
	"CAR": "Carrying", "BCV": "Ball Carrier Vision", "BTK": "Break Tackle", "TRK": "Trucking", "JKM": "Juke Move",
	"SPM": "Spin Move", "SFA": "Stiff Arm", "CTH": "Catching", "CIT": "Catch in Traffic", "SPC": "Spectacular Catch",
	"SRR": "Short Route Running", "MRR": "Medium Route Running", "DRR": "Deep Route Running", "RLS": "Release",
	"RBK": "Run Block", "RBP": "Run Block Power", "RBF": "Run Block Finesse", "PBK": "Pass Block",
	"PBP": "Pass Block Power", "PBF": "Pass Block Finesse", "IBL": "Impact Blocking", "LBK": "Lead Block",
	"TAK": "Tackle", "HPW": "Hit Power", "PUR": "Pursuit", "PRC": "Play Recognition", "BSH": "Block Shedding",
	"PMV": "Power Moves", "FMV": "Finesse Moves", "MCV": "Man Coverage", "ZCV": "Zone Coverage", "PRS": "Press",
	"KPW": "Kick Power", "KAC": "Kick Accuracy", "RET": "Kick Return",
}

# Passing
var completions := 0
var attempts := 0
var pass_yds := 0
var pass_tds := 0
var ints_thrown := 0
var sacks_taken := 0
var sack_yds_lost := 0
# Rushing
var rush_att := 0
var rush_yds := 0
var rush_tds := 0
var longest_rush := 0
# Receiving
var catches := 0
var rec_yds := 0
var rec_tds := 0
var targets := 0
var longest_catch := 0
# Defense
var solo_tackles := 0
var assist_tackles := 0
var sacks := 0.0
var ints := 0
var pick_six := 0
var int_return_yds := 0
var tfls := 0
# Kicking
var fg_made := 0
var fg_att := 0
var long_fg := 0
var xp_made := 0
var xp_att := 0
# Punting
var punts := 0
var punt_yds := 0
var punt_tb := 0
var punt_in20 := 0
var longest_punt := 0
# Returns
var kr_att := 0
var kr_yds := 0
var kr_long := 0
var kr_td := 0
var pr_att := 0
var pr_yds := 0
var pr_long := 0
var pr_td := 0


func _init(player_name: String, pos: String) -> void:
	name = player_name
	position = pos


## One rating (0-99). "OVR" is the overall; unknown codes read as 50.
func r(code: String) -> int:
	if code == "OVR":
		return ovr
	return attr.get(code, 50)


# ---------------------------------------------------------------- composite ratings
# What the play engines actually use. All on the 0-99 console scale.

func run_block() -> float:
	return 0.45 * r("RBK") + 0.2 * r("RBP") + 0.15 * r("RBF") + 0.1 * r("STR") + 0.1 * r("AWR")


func pass_block() -> float:
	return 0.45 * r("PBK") + 0.2 * r("PBP") + 0.15 * r("PBF") + 0.1 * r("STR") + 0.1 * r("AWR")


## Lead blocking for fullbacks / H-backs.
func lead_block() -> float:
	return 0.5 * r("LBK") + 0.3 * r("RBK") + 0.2 * r("IBL")


func pass_rush() -> float:
	var best := maxi(r("PMV"), r("FMV"))
	var other := mini(r("PMV"), r("FMV"))
	return 0.4 * best + 0.1 * other + 0.2 * r("BSH") + 0.15 * r("ACC") + 0.15 * r("STR")


func run_stop() -> float:
	return 0.35 * r("BSH") + 0.25 * r("TAK") + 0.15 * r("PUR") + 0.15 * r("PRC") + 0.1 * r("STR")


func tackling() -> float:
	return 0.5 * r("TAK") + 0.2 * r("PUR") + 0.15 * r("HPW") + 0.15 * r("PRC")


## Pursuit to the edge (outside runs, screens).
func range_rating() -> float:
	return 0.4 * r("SPD") + 0.3 * r("PUR") + 0.15 * r("ACC") + 0.15 * r("TAK")


func coverage() -> float:
	return 0.3 * r("MCV") + 0.3 * r("ZCV") + 0.15 * r("SPD") + 0.1 * r("COD") + 0.15 * r("PRC")


## A defender's chance to turn a pass into an interception.
func ball_skills() -> float:
	return 0.45 * r("CTH") + 0.3 * r("PRC") + 0.25 * r("ZCV")


func rush_inside() -> float:
	return 0.3 * r("BCV") + 0.25 * r("BTK") + 0.2 * r("TRK") + 0.1 * r("STR") + 0.15 * r("ACC")


func rush_outside() -> float:
	return 0.3 * r("SPD") + 0.2 * r("ACC") + 0.15 * r("AGI") + 0.15 * r("JKM") + 0.2 * r("BCV")


## 0 = short, 1 = intermediate, 2 = deep.
func qb_accuracy(depth: int) -> float:
	match depth:
		0: return 0.6 * r("SAC") + 0.2 * r("TUP") + 0.2 * r("AWR")
		1: return 0.6 * r("MAC") + 0.2 * r("TUP") + 0.2 * r("AWR")
	return 0.5 * r("DAC") + 0.25 * r("THP") + 0.1 * r("TUP") + 0.15 * r("AWR")


## Decision making (keeps interceptions down).
func qb_decision() -> float:
	return 0.6 * r("AWR") + 0.4 * r("TUP")


## Getting open at this depth (0 short, 1 intermediate, 2 deep).
func route(depth: int) -> float:
	match depth:
		0: return 0.5 * r("SRR") + 0.2 * r("RLS") + 0.15 * r("AGI") + 0.15 * r("CTH")
		1: return 0.5 * r("MRR") + 0.2 * r("RLS") + 0.15 * r("SPD") + 0.15 * r("CTH")
	return 0.45 * r("DRR") + 0.15 * r("RLS") + 0.25 * r("SPD") + 0.15 * r("SPC")


func hands() -> float:
	return 0.6 * r("CTH") + 0.4 * r("CIT")


func yac() -> float:
	return 0.25 * r("SPD") + 0.2 * r("ACC") + 0.2 * r("AGI") + 0.2 * r("BTK") + 0.15 * r("JKM")


func returner() -> float:
	return 0.4 * r("RET") + 0.25 * r("SPD") + 0.15 * r("ACC") + 0.1 * r("BCV") + 0.1 * r("AGI")


## "6'2\"" from inches.
func height_str() -> String:
	return "%d'%d\"" % [height / 12, height % 12] if height > 0 else "-"


func total_tackles() -> int:
	return solo_tackles + assist_tackles


func kicker_pts() -> int:
	return xp_made + 3 * fg_made


func yards_per_carry() -> float:
	if rush_att == 0:
		return 0.0
	return round(float(rush_yds) / rush_att * 10.0) / 10.0


func add_sack_taken(yds: int) -> void:
	sacks_taken += 1
	sack_yds_lost += yds


# "Longest" trackers: the first attempt always sets the long.
func check_long(gain: int) -> void:
	if rush_att == 1 or gain > longest_rush:
		longest_rush = gain


func check_long_rec(gain: int) -> void:
	if catches == 1 or gain > longest_catch:
		longest_catch = gain


func check_long_kr(gain: int) -> void:
	if kr_att == 1 or gain > kr_long:
		kr_long = gain


func check_long_pr(gain: int) -> void:
	if pr_att == 1 or gain > pr_long:
		pr_long = gain


func check_long_punt(gain: int) -> void:
	if punts == 1 or gain > longest_punt:
		longest_punt = gain

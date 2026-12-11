class_name Tendencies
extends RefCounted
## Tracks how often the human offense runs vs passes in each down-and-distance bucket,
## so the CPU defense can learn their tendencies over the game (like a real coordinator).

# buckets: 0 = 1st down, 1 = 2nd & short (<=3), 2 = 2nd & medium/long, 3 = 3rd/4th & short (<=2),
#          4 = 3rd/4th & medium (3-6), 5 = 3rd/4th & long (7+)
var runs := [0, 0, 0, 0, 0, 0]
var calls := [0, 0, 0, 0, 0, 0]


static func bucket(down: int, distance: int) -> int:
	if down <= 1:
		return 0
	if down == 2:
		return 1 if distance <= 3 else 2
	if distance <= 2:
		return 3
	return 4 if distance <= 6 else 5


func record(down: int, distance: int, run: bool) -> void:
	var b := bucket(down, distance)
	calls[b] += 1
	if run:
		runs[b] += 1


## Blends a prior run probability with what this player has actually done in this bucket.
func run_rate(down: int, distance: int, prior: float, prior_weight: float) -> float:
	var b := bucket(down, distance)
	return (prior * prior_weight + runs[b]) / (prior_weight + calls[b])


func reset() -> void:
	runs = [0, 0, 0, 0, 0, 0]
	calls = [0, 0, 0, 0, 0, 0]

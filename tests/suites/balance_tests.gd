extends "res://tests/test_base.gd"
## The balance bot (not in "all"; ./run_tests.sh balance).


# ------------------------------------------------------------------ balance

func _balance_tests() -> void:
	game.endless = false  # (an endless shift is never won)
	for diff in [0, 1, 2]:
		var wins := 0
		var runs := 5
		var notes: Array[String] = []
		for seed_value in range(runs):
			game.start_mission(diff, 1000 + seed_value)
			var t := 0.0
			var next_think := 0.0
			while game.is_playing() and t < 1500.0:
				if t >= next_think:
					next_think = t + 1.0
					_bot_step()
				game.step(DT)
				t += DT
			if game.won:
				wins += 1
			notes.append("%s %.0fs v-%d b-%d c%d" % ["W" if game.won else "L", game.mission_time, game.victims_lost, game.buildings_lost, game.accidents_cleared])
		var name: String = D.DIFFICULTY[diff].name
		var txt := "%d/%d  [%s]" % [wins, runs, ", ".join(notes)]
		if diff == 0:
			check("bot wins every Easy run", wins == runs, txt)
		elif diff == 1:
			check("bot wins most Normal runs", wins >= runs - 1, txt)
		else:
			print("INFO Hard: " + txt)
	_town_balance_tests()


## The bot wins Easy in Maple Hill and in every kind of random map too (alone: --suite=balance_towns).
func _town_balance_tests() -> void:
	game.endless = false  # (an endless shift is never won)
	var dnotes: Array[String] = []
	var dwins := 0
	var runs_d := [["maple", 0], ["random", 11], ["random", 3], ["random", 8]]  # villages, villages, city, mixed
	for r in runs_d:
		game.district = r[0]
		game.city_seed = r[1]
		game.start_mission(0, 2000 + int(r[1]))
		var t := 0.0
		var next_think := 0.0
		while game.is_playing() and t < 1500.0:
			if t >= next_think:
				next_think = t + 1.0
				_bot_step()
			game.step(DT)
			t += DT
		if game.won:
			dwins += 1
		dnotes.append("%s/%d %s %.0fs v-%d b-%d" % [r[0], r[1], "W" if game.won else "L", game.mission_time, game.victims_lost, game.buildings_lost])
	game.district = "square"
	check("bot wins Easy in other districts", dwins == runs_d.size(), ", ".join(dnotes))


func _bot_step() -> void:
	Autopilot.think(game)

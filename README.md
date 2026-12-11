# Pixel Pigskin 27

A pixel-art football game built in Godot 4.5 with Claude Code. Call the play, then play it:
throw, run, rush the passer, and return kicks yourself, with every player on the field run by a
30 Hz simulation.

## Features
- **Action mode:** real-time snaps with an 8-direction pixel-art animation system. Includes throws with a windup and release, catch styles that bring the hands to the ball, PBUs, interceptions, tackles that fall the right way, jukes, spins, stiff arms, hurdles and dives.
- **Line play:** pass-rush moves (bull, swim, spin, rip, club, chop, cross chop, long arm) and line stunts (TE, ET, twist).
- **Pre-snap:** motion with the stick, switch players with the D-pad, coach play suggestions based on personnel, formation and situation.
- **Penalties:** 20+ pro-style penalties with accept/decline (A accepts, X declines).
- **2 players:** one player on offense (and kicking), the other on defense (and returning kicks). Needs a controller: keyboard + controller, or two controllers.
- **Jersey select:** pick home, away or alternate uniforms before each game; clashing colors switch automatically.
- **Kicking:** a kick meter that shows where the ball will come down. Kickoffs use modern dynamic-kickoff rules.
- **Franchise mode:** a 32-team league with drafts, trades, injuries, awards, an All-Star Game, the Pigskin Bowl and a Hall of Fame. Schedules are built with a pro-style rotation formula.
- **Sim mode:** call the plays and watch them, or supersim to the end of a drive, quarter or game.

## Play it
Download the latest build from the **Releases** page:
- **macOS:** `PixelPigskin27-macOS.zip`. Unzip it, then right-click *Pixel Pigskin 27* and choose **Open** (the app isn't notarized).
- **Windows:** `PixelPigskin27-Windows.zip`. Unzip it and run `PixelPigskin27.exe`.

Pick **Play Now**, choose your team and an opponent, then call the plays and play every snap.
A controller works best (Xbox/PlayStation layout); the keyboard works too.
For **2 Players**, plug in a controller first: with one controller, Player 1 uses the keyboard and Player 2 the controller.

## Run from source
Open `project.godot` in Godot 4.5+ and press F5, or:

    /path/to/Godot --path .

F11 toggles fullscreen.

## Controls (action mode)
|                     | Keyboard                 | Controller            |
|---------------------|--------------------------|-----------------------|
| Move / sprint       | WASD / Shift             | Left stick / RT       |
| Snap                | Space                    | A                     |
| Throw to receiver   | 1-5 (Shift = lob)        | A / B / X / Y / RB    |
| Juke / spin / stiff arm / hurdle | Q, E / J / K / L | Right stick / B / A / Y |
| Pass-rush moves     | 1-6                      | Right stick, A, LB, RB|
| Switch player       | Z (pre-snap), Q          | D-pad left/right, B   |
| Kick meter          | Space (power, accuracy), A/D aim | A, left stick |
| Commentary on/off   | C                        |                       |

Play calling: Q/W/E pick a card, A/D change page, S goes back, X calls a timeout.

## Tests
    GD=/path/to/Godot
    $GD --headless --path . --script res://tests/sim_test.gd       # full CPU games, checks every snap
    $GD --headless --path . --script res://tests/action_test.gd    # live action-mode games
    $GD --path . -- --shots=/tmp/shots --kickoff                   # scripted screenshots

## Layout
- `scripts/sim`: the play simulation (agents, blocking, routes, coverage, tackling, kicks)
- `scripts/core`: game rules, clock, penalties, CPU coach, play calling
- `scripts/ui`: screens, the live field camera, pixel sprites
- `scripts/franchise`: seasons, schedules, stats, injuries
- `data/rosters`: one text file per team

## Original content
All teams, logos, players, broadcast graphics and music are original to this game. Every team name, logo and player is fictional. Team logos and title art were generated with Python and Pillow. The music is synthesized chiptune written for the game.

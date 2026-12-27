# Alien tactics playtest notes

## Telegraphed attacks and the evasive burst

These numbers predate longer leashes, hunting and pursuit speeds (#330) and Last Light (#312). Aliens now close on a pilot who stays out of range, so the kiting rows need a new run.

These runs compare the tactics build described further below (before) with telegraphed attacks and the evasive burst (after). Kiting won all 736 encounters before and loses 64 now: every Siegebreaker and Ascendant duel. Holding still costs 1.5–1.6 times as much health as skilled flying against each M1 type.

Reacting is what pays, and it pays most at long range. The skirmishing pilot flies the same course as the kiting pilot but answers each lock. It loses 1.6% instead of 10.6% against a Sentinel and 3.8% instead of 20.4% against a Heavy, and it wins 735 of 736 encounters. Range is still an advantage, but a pilot now has to fly for it.

Not everything reached its target:

- Reacting inside alien laser range costs more than plain kiting in 17 of 23 encounters, all three M1 types included. Automatic lasers still hit without a miss there, so the close fight has a floor that no dodge removes.
- Plain kiting still beats every other style against the Marauder, Ravager and Shardling. Leashes stop a charge short of a pilot who keeps backing away, and Shardlings have no telegraphed attack.
- Skirmishing comes close to winning everything. It depends on reactions, unlike kiting, but it may still be too safe.
- Outside M1, holding still costs less than 1.5 times as much as skilled flying against the Marauder (1.46), Shardling, Overlord, Veilcaster, Ascendant and two of the groups. The Overlord, Veilcaster and Ascendant defeat a stationary pilot outright, which caps the ratio. The in-range pilot still loses every Ascendant duel and 8 of 32 against the Overlord.

### The reacting pilots

`skilled` flies the 155 m orbit and `skirmish` flies the 285 m kite. Both read only what the warnings show: a committed line, whether it is a fan, and a boss's wind-up. They start to react 0.28–0.50 s after the lock appears and miss 12% of warnings. They reverse their strafe, or climb or dive for a fan, and press the evasive burst. They never see a cooldown, a future aim or a hit test. Against boss volleys they only change course. The four older strategies and the fittings are unchanged. In the "before" build the same pilots have nothing to react to except boss volleys, and no burst.

Bots are not people. They never lose sight of an opponent, never tire, always break the right way and cannot be startled. Human playtesting still has to answer whether the warnings can be read in a busy fight, whether 0.4 s of lock plus flight time feels fair at a real connection's delay, whether X is comfortable next to WASD, and whether outer-sector groups become exhausting.

### Results

Each cell shows mean **percentage of starting hull plus shield missing at termination**, before → after, over 32 seeds. Wins after the change appear in parentheses when below 32. The last column divides holding still by skilled flying on the new build.

| Opponents | Hold | Rush | Orbit | Kite | Skilled | Skirmish | Hold ÷ skilled |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Scout | 12.9 → 14.7 | 13.6 → 22.5 | 13.5 → 9.6 | 2.3 → 3.9 | 13.5 → 9.7 | 2.3 → 2.5 | 1.53 |
| Sentinel | 17.5 → 22.9 | 18.0 → 23.4 | 18.0 → 23.4 | 0.5 → 10.6 | 18.0 → 14.4 | 0.5 → 1.6 | 1.59 |
| Heavy | 27.8 → 34.6 | 29.1 → 33.6 | 29.1 → 31.6 | 2.8 → 20.4 | 29.1 → 21.2 | 2.8 → 3.8 | 1.63 |
| Skirmisher | 6.7 → 5.5 | 6.9 → 8.9 | 6.9 → 4.4 | 0.1 → 0.4 | 6.9 → 3.6 | 0.1 → 0.3 | 1.53 |
| Raider | 19.3 → 27.5 | 19.8 → 28.3 | 19.8 → 27.4 | 0.5 → 18.0 | 19.8 → 14.0 | 0.5 → 0.9 | 1.97 |
| Marauder | 38.1 → 40.5 | 38.8 → 45.0 | 38.7 → 27.7 | 5.4 → 5.1 | 38.7 → 27.7 | 5.4 → 6.4 | 1.46 |
| Warden | 50.3 → 56.2 | 51.2 → 57.2 | 51.2 → 52.4 | 7.8 → 31.4 | 51.2 → 35.6 | 7.8 → 6.0 | 1.58 |
| Ravager | 69.4 → 72.8 | 70.2 → 82.1 | 70.2 → 48.8 | 13.5 → 8.2 | 70.2 → 48.0 | 13.5 → 17.3 | 1.52 |
| Overlord | 100.0 → 100.0 (0/32) | 98.1 → 100.0 (0/32) | 100.0 → 100.0 (0/32) | 16.3 → 58.6 | 100.0 → 82.6 (24/32) | 16.3 → 11.8 | 1.21 |
| Shardling | 6.0 → 6.0 | 6.2 → 6.2 | 6.2 → 6.2 | 0.2 → 0.2 | 6.2 → 6.2 | 0.2 → 0.2 | 0.97 |
| Spireguard | 19.2 → 22.4 | 18.3 → 21.3 | 19.7 → 22.6 | 1.4 → 14.9 | 19.7 → 14.9 | 1.4 → 2.4 | 1.51 |
| Mothership | 35.8 → 39.0 | 25.2 → 25.7 | 5.6 → 6.4 | 4.9 → 45.6 | 14.4 → 14.0 | 1.8 → 3.8 | 2.79 |
| Husk | 10.3 → 11.5 | 10.4 → 11.9 | 10.8 → 7.0 | 1.7 → 4.6 | 10.8 → 6.5 | 1.7 → 1.5 | 1.76 |
| Bulwark | 38.5 → 44.0 | 39.2 → 45.0 | 39.1 → 40.4 | 4.6 → 24.3 | 39.1 → 27.5 | 4.6 → 4.7 | 1.60 |
| Siegebreaker | 100.0 → 100.0 (0/32) | 100.0 → 100.0 (0/32) | 27.7 → 28.2 | 1.9 → 100.0 (0/32) | 18.4 → 18.5 | 1.0 → 6.7 | 5.40 |
| Wisp | 22.2 → 22.7 | 22.7 → 29.4 | 22.7 → 14.0 | 5.1 → 8.9 | 22.7 → 13.2 | 5.1 → 3.7 | 1.71 |
| Veilcaster | 92.9 → 100.0 (0/32) | 93.2 → 100.0 (0/32) | 93.1 → 100.0 (0/32) | 3.6 → 65.7 | 93.1 → 67.8 (31/32) | 3.6 → 2.6 | 1.48 |
| Ascendant | 100.0 → 100.0 (0/32) | 100.0 → 100.0 (0/32) | 100.0 → 100.0 (0/32) | 6.0 → 100.0 (0/32) | 99.7 → 99.8 (0/32) | 3.0 → 18.8 (31/32) | 1.00 |
| Scout + Scout | 3.8 → 4.2 (29/32) | 4.8 → 9.3 | 4.1 → 2.2 | 0.2 → 0.5 | 4.1 → 2.7 | 0.2 → 0.2 | 1.54 |
| Heavy + Scout + Sentinel | 42.9 → 52.9 | 54.4 → 63.4 | 53.0 → 58.5 | 5.0 → 25.4 | 53.0 → 43.5 | 5.0 → 6.7 | 1.22 |
| Spireguard + Shardling + Shardling | 31.8 → 35.6 | 31.8 → 34.8 | 32.9 → 35.8 | 9.8 → 24.1 | 32.9 → 28.2 | 9.8 → 12.9 | 1.27 |
| Bulwark + Husk + Husk | 31.6 → 38.8 | 33.4 → 40.6 | 33.4 → 38.5 | 15.3 → 21.0 | 33.4 → 25.4 | 15.3 → 12.5 | 1.53 |
| Veilcaster + Wisp + Wisp | 82.6 → 98.6 (8/32) | 85.1 → 98.6 (26/32) | 85.0 → 91.2 | 46.3 → 60.6 | 85.0 → 59.1 | 46.3 → 30.3 | 1.67 |

| Strategy | Wins before → after | Losses before → after | Encounters won in every trial |
| --- | ---: | ---: | ---: |
| Hold position | 638 → 581 | 95 → 152 | 19 → 17 |
| Rush to 35 m | 662 → 602 | 74 → 134 | 20 → 18 |
| Orbit at 155 m | 672 → 640 | 64 → 96 | 21 → 20 |
| Kite at 285 m | 736 → 672 | 0 → 64 | 23 → 21 |
| Skilled: orbit and react | 673 → 695 | 63 → 41 | 21 → 20 |
| Skirmish: kite and react | 736 → 735 | 0 → 1 | 23 → 22 |

The encounter script and seeds are the ones under [Reproduce](#reproduce). All 108 single-opponent rows were identical in three runs, before and after merging `main` at `73431ddc` and before and after the rule that slows aliens nobody has attacked. The [attack checks](../tests/alien_attacks_test.gd) cover the telegraph, the committed direction, dodging, cover, one hit per volley and the burst itself. `tests/attack_warning_playthrough.gd` renders each stage.

### First upgrade with a starter ship

The [progression playtest](../tests/progression_playthrough.gd) flies a new Waymark until it can fit a second laser. Its pilot rushes the nearest Scout, never dodges and never uses the burst. Six pilots per build ran at the same time on one PC:

| Build | Fitted | Time to fit | Median | Rescues per pilot |
| --- | ---: | --- | ---: | --- |
| `main` at `c4c7561b` | 5 of 6 | 14.8, 15.1, 15.1, 15.3, 28.5 min | 15.1 min | 1, 3, 1, 1, 12; 1 in the failed run |
| Dodgeable combat | 6 of 6 | 11.9, 12.5, 12.7, 12.9, 13.3, 13.6 min | 12.8 min | 2, 0, 0, 1, 0, 0 |

Every pilot beat its Scouts with the starter ship. Don't read the difference as a speedup. Alien homes are random, and most rescues followed a Scout that happened to patrol beside a Heavy or a Sentinel. Those guards already destroyed starter ships with lasers alone on `main`. An earlier set of three pilots on the tactics build had no rescues and a 13.4-minute median. The failed run on `main` ended when the autopilot reported a blocked route for two minutes.

The first trial of the new attacks also let a guard open with its heaviest shot on anyone flying past, and four rescues followed among three pilots. An alien that nobody has damaged now takes four times as long. A Heavy's bolt still finishes a starter ship that lingers near it: 60,000 damage against 116,000 hull.

The bot's time is at or just under the 15–30 minute target on both builds. It has no menus to read and no story to follow, so a new player should take longer. That needs a human playtest.

### Server cost

`stress` now marks every ship as attacked, so all of them also ready their heavy attack. Three alternating runs of the crowded Sylith arena gave a median `SessionCombat.tick` of 0.587, 0.951 and 0.581 ms before and 0.656, 0.652 and 0.655 ms after, with other work running on the same PC. The ten-client WSL workload below was not repeated.

## What changed in combat with alien tactics

The largest differences showed up against the bosses. In 32 matched Siegebreaker duels, the orbiting pilot went from zero wins to 32. Holding position still lost all 32. Against the Ascendant, orbiting pilots survived 25.2 seconds on average, up from 4.9 seconds, but still lost every duel. The Ascendant anticipates a steady turn. A useful next playtest is to reverse direction after it aims.

Close passes also mattered against the Overlord. Rushing won 22 of 32 duels, up from zero, at a mean cost of 98% of starting health across wins and losses. Most ordinary enemies changed where they flew more than how much damage they dealt in open space. Automatic tracking and the broad firing arc still make steady, predictable movement risky.

Kiting won all 736 encounters on each build. It still exploits the intended range advantage, even though several pursuers now inflict more damage during the approach. For example, the Wisp took 5.1% of the kiting pilot's health on average, up from 0.9%. Open-space bots can keep their aim on target indefinitely. These results don't predict full gate clears, progression balance or a human pilot's ability to see and react to the patterns.

### Iteration

In an early eight-seed trial the Siegebreaker barely touched a steadily orbiting pilot (0.9% mean health lost). It now aims 1.5 seconds ahead in later phases and commits to that direction, so a change of course can dodge the salvo. The same eight seeds averaged 24.7% lost after adding the lead. The final 32-seed set averaged 27.7%. The first Scout pair also kept shooting during their breakaways. They now turn away and stop shooting for the last 1.2 seconds of each eight-second cycle, leaving an opening between passes. Alien health, movement speed, damage, shot intervals, ranges and payouts are unchanged.

## Paired simulation

Each cell shows mean **percentage of starting hull plus shield missing at termination**, before → after. This includes shield recovery, radiation, deaths and timeouts. Compare builds within each row because fittings vary by encounter.

| Opponents | Hold | Rush | Orbit | Kite |
| --- | ---: | ---: | ---: | ---: |
| Scout | 13.8 → 12.9 | 14.6 → 13.6 | 14.6 → 13.5 | 1.6 → 2.3 |
| Sentinel | 17.5 → 17.5 | 18.0 → 18.0 | 18.0 → 18.0 | 0.5 → 0.5 |
| Heavy | 27.8 → 27.8 | 29.1 → 29.1 | 29.1 → 29.1 | 1.9 → 2.8 |
| Skirmisher | 6.7 → 6.7 | 6.9 → 6.9 | 6.9 → 6.9 | 0.1 → 0.1 |
| Raider | 19.3 → 19.3 | 19.8 → 19.8 | 19.8 → 19.8 | 0.5 → 0.5 |
| Marauder | 38.1 → 38.1 | 38.8 → 38.8 | 38.7 → 38.7 | 2.6 → 5.4 |
| Warden | 50.3 → 50.3 | 51.2 → 51.2 | 51.2 → 51.2 | 5.4 → 7.8 |
| Ravager | 69.4 → 69.4 | 70.2 → 70.2 | 70.2 → 70.2 | 9.7 → 13.5 |
| Overlord | 100.0 → 100.0 | 100.0 → 98.1 | 100.0 → 100.0 | 14.3 → 16.3 |
| Shardling | 6.8 → 6.0 | 6.9 → 6.2 | 6.9 → 6.2 | 0.1 → 0.2 |
| Spireguard | 19.2 → 19.2 | 19.7 → 18.3 | 19.7 → 19.7 | 1.6 → 1.4 |
| Mothership | 66.7 → 35.8 | 68.5 → 25.2 | 68.5 → 5.6 | 9.7 → 4.9 |
| Husk | 11.3 → 10.3 | 11.5 → 10.4 | 11.5 → 10.8 | 0.3 → 1.7 |
| Bulwark | 38.5 → 38.5 | 39.2 → 39.2 | 39.1 → 39.1 | 3.0 → 4.6 |
| Siegebreaker | 100.0 → 100.0 | 100.0 → 100.0 | 100.0 → 27.7 | 6.7 → 1.9 |
| Wisp | 24.8 → 22.2 | 25.1 → 22.7 | 25.1 → 22.7 | 0.9 → 5.1 |
| Veilcaster | 92.7 → 92.9 | 93.1 → 93.2 | 93.1 → 93.1 | 4.3 → 3.6 |
| Ascendant | 100.0 → 100.0 | 100.0 → 100.0 | 100.0 → 100.0 | 19.2 → 6.0 |
| Scout + Scout | 3.9 → 3.8 | 5.0 → 4.8 | 4.7 → 4.1 | 0.1 → 0.2 |
| Heavy + Scout + Sentinel | 43.0 → 42.9 | 54.6 → 54.4 | 53.6 → 53.0 | 6.3 → 5.0 |
| Spireguard + Shardling + Shardling | 32.7 → 31.8 | 34.0 → 31.8 | 33.7 → 32.9 | 10.3 → 9.8 |
| Bulwark + Husk + Husk | 33.1 → 31.6 | 34.8 → 33.4 | 34.7 → 33.4 | 16.0 → 15.3 |
| Veilcaster + Wisp + Wisp | 86.1 → 82.6 | 88.4 → 85.1 | 88.2 → 85.0 | 49.9 → 46.3 |

| Strategy | Wins before → after | Losses before → after | Timeouts before → after |
| --- | ---: | ---: | ---: |
| Hold position | 638 → 638 | 95 → 95 | 3 → 3 |
| Rush to 35 m | 640 → 662 | 96 → 74 | 0 → 0 |
| Orbit at 155 m | 640 → 672 | 96 → 64 | 0 → 0 |
| Kite at 285 m | 736 → 736 | 0 → 0 | 0 → 0 |

All six timeouts were stationary pilots facing two Scouts. An outlying second target can stay beyond laser and detection range. The pilot never advances to finish the fight. A second full run on the tactics build reproduced all 92 summary rows exactly. So did a rerun on 22 December after merging `main` at `2ac687ef`, which added campaign interceptors, larger sectors and cruise.

### Reproduce

Use the same [encounter script](../tests/alien_encounters.gd) in an imported checkout of baseline `959877d` and this branch. Run from each project root in a fresh PowerShell process. The optional argument is the number of seeds per cell. Each output row reports opponent list, strategy, trials, wins, losses, mean health missing (%) and mean seconds.

```powershell
$env:APPDATA = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $env:APPDATA | Out-Null
$env:DORBIT_TEST_PROFILE = "isolated"
$engine = "$env:LOCALAPPDATA/Programs/Godot/4.7.2-stable/Godot_v4.7.2-stable_win64_console.exe"
& $engine --path . --headless --audio-driver Dummy --script res://tests/alien_encounters.gd -- 32
```

The two 2,944-encounter runs use seeds 74123–74154, 18 single types, five groups and four strategies. Each seed varies pilot position, strafe direction, alien yaw and patrol time. The pilot turns toward opponents in list order and holds laser fire, re-engaging after a return. A lone Scout faces the starter Waymark. Other trials use a Longspan with 13 Ward VI and two Vector VI generators. The first enemy's hull determines the laser fitting and ammo in `fit()`. Boss trials use Pulse IV.

The simulator runs fixed 60 Hz steps for up to 65 simulated seconds inside a physics frame. It invokes production targeting, flight, collision, radiation, firing, shield and damage methods. The empty range omits scenery, progression, rescues, rockets, respawns and wave management. Boss duels isolate the boss. The separate [gate integration test](../tests/galaxy_gates_test.gd) exercises real clients, waves, phase notices, escort launches and rewards. The [tactics checks](../tests/alien_tactics_test.gd) exercise cover, coordination, authority, recovery windows and phase changes.

## Pursuit speed

On 24 December a playtest found aliens too slow for the pilot's ship. Ordinary types now fly about a third faster and sprint at a pilot who hits them from beyond their range. The tables above predate this change. The runs below use the same simulator with eight seeds, a 150-second limit and two pilots that stay near the alien's home. "Backs off" retreats in an arc at cruise speed. "Boosts" does the same and boosts whenever the alien gets within 15 m of its weapon range. Cells show wins and mean health missing, before → after.

| Ship and opponent | Backs off | Boosts |
| --- | ---: | ---: |
| Starter Waymark, Scout | 8, 3% → 8, 10% | 8, 2% → 8, 4% |
| Starter Waymark, Sentinel | 8, 13% → 0, 100% | 8, 9% → 8, 77% |
| Starter Waymark, Heavy | 8, 30% → 0, 100% | 8, 22% → 0, 100% |
| Upgraded Waymark, Sentinel | 8, 13% → 8, 44% | 8, 8% → 8, 8% |
| Upgraded Waymark, Heavy | 8, 27% → 0, 100% | 8, 16% → 8, 43% |

The upgraded Waymark carries four Tern I lasers, four Ward II shields and two Vector II generators. These bots fly simple patterns, so the numbers compare builds rather than predict a person's results.

## Ten simultaneous pilots

### Dedicated server

Godot 4.7.2 on Ubuntu in WSL2, Ryzen 7 9800X3D. Each run used one local dedicated server and ten separate headless ENet clients on loopback. The [server workload](../tests/server_workload.gd) used `--scenario=single-map --map=0 --seconds=60 --warmup=10`, separate disposable profiles and the ordinary movement, persistence, combat and snapshot paths. The launch parameters match [benchmark_server.py](../tools/benchmark_server.py). This run measured server timings without packet capture. All ten pilots moved, damaged enemies and fired lasers. Activity assertions and clean shutdown passed.

Times are milliseconds in the server's physics callback. The alien phase covers alien updates and the gate director. The pre-fire retreat check runs earlier and is included in the whole tick. The last two measurements ran back to back with the suites stopped.

| Run | Mean | p95 | p99 | Max | Alien mean | Alien p95 | Ticks over 16.67 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline 1 | 1.168 | 2.232 | 3.107 | 7.704 | 0.180 | 0.264 | 0 |
| Baseline 2 | 1.282 | 2.888 | 3.767 | 37.762 | 0.194 | 0.308 | 1 |
| Baseline 3 | 1.221 | 2.313 | 3.266 | 200.905 | 0.182 | 0.320 | 1 |
| Tactics 1 | 0.981 | 2.056 | 2.482 | 6.196 | 0.184 | 0.303 | 0 |
| Tactics 2 | 1.180 | 2.608 | 3.331 | 8.308 | 0.208 | 0.323 | 0 |
| Tactics 3 | 1.579 | 3.109 | 6.907 | 100.436 | 0.299 | 0.384 | 6 |
| Isolated baseline | 1.340 | 2.537 | 3.087 | 329.684 | 0.192 | 0.299 | 1 |
| Isolated tactics | 0.978 | 1.946 | 2.279 | 12.387 | 0.182 | 0.304 | 0 |

The first six runs had varying background load and randomized homes. Median run p95 rose from 2.313 to 2.608 ms for the whole tick and from 0.308 to 0.323 ms for the alien phase. Tactics 3 overlapped both platform suites. Its worst tick spent 97.5 ms in pilot combat, and a separate tick spent 73.4 ms in alien combat. Both baseline overruns were dominated by pilot combat. These wall-clock samples include scheduling stalls. The isolated comparison ran at 59.83 and 60.01 ticks/s respectively. Its baseline outlier spent 328.95 ms in pilot combat. The isolated alien p95 increase was 0.005 ms. The tactics build fired 20 alien shots versus 24 on the baseline, with 11 kills in each run. Variation in combat activity and host load limits conclusions about speedups.

### Crowded arena

Pass `stress` instead of `32` to the encounter script to measure [SessionCombat.tick](../scripts/session_combat.gd) at full Sylith occupancy. Ten pilots follow circular paths while all 20 arena ships can attack. The rest of the world roster is present. Pilots have extra hull to sustain the load. There are no pilot firing commands, save operations, network sends or wave changes. The test warms up for 300 ticks, then measures 3,600. It isolates the combat pass and excludes the rest of the server tick.

| Run | Baseline mean | Tactics mean | Baseline p95 | Tactics p95 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 0.651 ms | 0.627 ms | 0.726 ms | 0.692 ms |
| 2 | 0.697 ms | 0.623 ms | 0.990 ms | 0.684 ms |
| 3 | 0.759 ms | 0.659 ms | 0.982 ms | 0.750 ms |

In these alternating runs the median p95 was 0.982 ms before and 0.692 ms after. The server now skips the pre-fire target scan for dormant, dead and returning aliens. This saves work even though ships in combat make more decisions.

These measurements cover local simulation only. Human playtesting is still needed for reaction time, wing coordination, complete gate difficulty and performance on the intended host.

# Alien tactics playtest notes

## What changed in combat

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

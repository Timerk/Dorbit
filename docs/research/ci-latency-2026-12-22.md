# Cutting Dorbit's PR validation time by 30%

Research on 22 December 2026 against [main at 28cb7308](https://github.com/Timerk/Dorbit/tree/28cb73086cc9cd9403dbf621e798e0129c4df4b6). This is a proposed experiment. No workflow, test, cache or protection settings changed.

**Try a different schedule inside the two existing platform jobs first.** Run combat effects and the degraded-network playthrough together at the current concurrency. Then use four workers for the other groups, starting the longest first. Keep the two phases in one invocation of the test runner. At 20% longer task durations during the four-worker phase, replaying 49 PRs takes the median from **17m 31s to 11m 41s** (33.3% shorter). This clears the 30% target by only 35 seconds. At 30% longer task durations it misses. A hosted trial is essential.

The slowest PRs need a second change. The same replay takes the 90th percentile from 25m 37s to 19m 34s (23.6%). Six PRs spent 7–19 minutes on at least one initial import. A cache experiment below targets work repeated across pushes to the same PR.

## What developers wait for

At measurement time [main's protection](https://api.github.com/repos/Timerk/Dorbit/branches/main/protection) required an up-to-date branch and the checks `changes`, `linux-server` and `windows`. The [validation workflow](../../.github/workflows/validate.yml) runs the platforms concurrently after `changes`. I measured from workflow creation through the later platform completion, including queueing, setup, checks, packaging and uploads. The target is 70% of 1,051 seconds, or **735.7 seconds**. A whole-second result must be 12m 15s or faster.

The contiguous window from [run 1063](https://github.com/Timerk/Dorbit/actions/runs/51066192374) to [1150](https://github.com/Timerk/Dorbit/actions/runs/51179297557) covers 13:12–21:52 UTC by creation time. Of 68 PR validations, 49 succeeded on the first attempt across 27 head branches, 15 were cancelled, three failed and one succeeded on rerun. All 49 ran both game suites. The other 20 validations were main pushes. This is a busy single day with changing assets and tests. The conclusion applies to full builds in this workload.

| Measured interval | Median | p90 |
| --- | ---: | ---: |
| Creation through classification | 16 s | 32 s |
| Creation through Windows completion | 1,051 s | 1,487 s |
| Creation through Linux completion | 812 s | 1,240 s |
| Required checks, later finish per run | **1,051 s** | **1,537 s** |
| Windows suite alone | 853 s | 1,039 s |
| Linux suite alone | 626 s | 786 s |
| Initial import on Windows / Linux | 12 / 9 s | 442 / 403 s |
| Windows / Linux after the suite | 76 / 90 s | 101 / 107 s |

These intervals overlap. Windows finished last 44 times and Linux five. Even instantaneous Windows validation leaves Linux's 13m 32s median, a maximum 22.7% improvement. Removing both initial imports entirely leaves a 1,020 s median. Removing both full checkouts leaves 998 s. Those bounds use each run's two finish times before taking the median.

The [October work](../ci-performance.md) already introduced validated incremental imports, two workers per OS, cancellation of superseded PR runs and docs-only skips. The [current manifest](../../tools/check-suites.json) now has 77 Windows groups with 117 commands and 73 Linux groups with 101 commands. In [run 1150 on Windows](https://github.com/Timerk/Dorbit/actions/runs/51179297557/job/158069647711) and [Linux](https://github.com/Timerk/Dorbit/actions/runs/51179297557/job/158069647706), both reused all 547 resources. Their test suites still took 1,108 and 788 seconds.

## How much each schedule could save

The table models the **same 49 runs**. All options keep every invocation. The percentage compares medians. A slowdown applies to the duration of individual groups competing for CPU, memory or disk.

| Schedule on both platforms | Median | Reduction | p90 |
| --- | ---: | ---: | ---: |
| Observed, two workers in manifest order | 17m 31s | — | 25m 37s |
| Two workers, longest first | 16m 39s | 5.0% | 24m 48s |
| Three, longest first, no slowdown | 12m 10s | 30.6% | 20m 05s |
| Three, longest first, 10% slower groups | 13m 04s | 25.4% | 21m 01s |
| Four, manifest order, 20% slower groups | 12m 38s | 27.9% | 20m 42s |
| Four, longest first, 20% slower groups | 11m 15s | 35.8% | 19m 09s |
| **Two sensitive groups first, then four workers with 20% slowdown** | **11m 41s** | **33.3%** | **19m 34s** |
| Same two phases with 30% slowdown | 12m 20s | 29.5% | 20m 14s |
| Two runners per OS, two workers each, 10% slowdown and 60 s extra | 11m 44s | 33.0% | 19m 41s |

The proposed two phases save 30.7% on the mean (1,106 → 766 s). They save at least 30% relative to each PR's own baseline on 40 of 49 runs. In the 42 runs with both initial imports under one minute the median moves from 1,028 to 684 s. In the seven with a longer import it moves from 1,548 to 1,334 s. The goal here is a median across PRs. Individual results vary.

### Why change the order

[The runner](../../tools/check-game.py) submits whole groups in manifest order. The 12-command Windows settings group runs last and took a median 110 s. Linux's late shutdown group took 67 s. One worker can finish its queue while the other still has a restart sequence to complete. On Windows the median gap between actual duration and half the sum of command times was 51 s, on Linux 23 s. This bounds what better balancing alone can do on two workers.

The runner accepts one to four workers. Both platform jobs set `DORBIT_TEST_WORKERS=2`. Raising that value alone leaves the expensive restart sequence at the end. Passing differently ordered names to `--groups` also leaves manifest order intact.

For the trial, use a CI-only scheduling option in [check-game.py](../../tools/check-game.py). After enumerating and filtering, put `combat_effects_test` and `degraded_network_playthrough` in the first pool with two workers. Wait for both, then submit the remaining groups to a four-worker pool in descending order of checked-in per-OS median duration. Give unseen groups a default weight. Keep the original indices for UDP offsets and the manifest order within each group. Preserve isolated profiles, the 180 s command timeout, error scanning on successful exits and one complete JSON report. [The CI helper tests](../../tests/ci_performance_test.py) should verify exactly-once coverage and that a failure from either pool fails the job.

### Local Windows check

On an eight-core Windows desktop with the shared Godot 4.7.2 console executable, I ran the same 16 groups (24 commands) headlessly after a successful import. Times cover the selected tests only.

| Schedule | Elapsed | Result |
| --- | ---: | --- |
| Two workers in existing order | 263.11 s | All passed |
| Four workers in existing order | 171.84 s | Two assertions failed in one command |
| Two sensitive groups, then four workers longest first | 158.24 s | All passed, 39.9% shorter than the first run |

The four-worker failure involved [particle cleanup and camera reset](../../tests/combat_effects_test.gd#L965-L980). I repeated the first four groups with 4, 2, 2 and 4 workers. All four repeats passed (35.71, 49.19, 48.45 and 33.10 s). Other Godot processes were present during the initial comparison, and machine load varied. The cause remains open. The [degraded-network test](../../tests/degraded_network_playthrough.gd#L201-L262) also checks 1,200 physics ticks against a 26 s deadline. Keep both groups at two workers for the first trial. Do not relax assertions or timeouts.

The initial four-worker run used 614 summed command-seconds versus 510 at two workers, about 20% more. This motivates a stress case, not an estimate of hosted contention. The proposed run used 505. GitHub lists [four CPUs and 16 GB on each public x64 runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). No full hosted comparison was run.

<details>
<summary>Local reproduction and group selection</summary>

After `tools/dev.ps1 setup` and `tools/dev.ps1 import`, run [check-game.py](../../tools/check-game.py) with the shared console executable, `--suite windows --workers 2 --groups` and these names. Repeat with four workers. The smaller repeats use the first four names.

```text
web_build_test test_profile_test combat_effects_test network_test
netcode_reconciliation degraded_network_playthrough alien_sector_test
connected_maps_playthrough map_layout_playthrough hud_playthrough
autopilot_test equipment_test shop_test main_menu_test ships_test flight_playthrough
```

For the proposed run a temporary harness called the existing `commands`, `run_group` and `port_offset` functions with original suite indices and fresh profiles. It joined the two first-phase groups, then submitted the others to four workers in this order.

```text
main_menu_test test_profile_test autopilot_test netcode_reconciliation
web_build_test ships_test alien_sector_test connected_maps_playthrough
flight_playthrough equipment_test map_layout_playthrough shop_test
hud_playthrough network_test
```

I verified the sorted command lists including arguments matched the baseline. This small, nonrandom sample and a single passing two-phase run establish feasibility only.

</details>

## Reduce repeat imports on the slowest PRs

I recalculated Windows import keys using [the repository's input and dependency code](../../tools/import-cache.py) over Git archives of ten run head SHAs. The keys matched the logged Windows cache keys for the comparisons below. These are input comparisons, not evidence that a specific old output was still available or safe to restore.

| Earlier → later validation on the same branch | Earlier input fingerprints still matching | What the later Windows job actually reused | Later initial import |
| --- | ---: | ---: | ---: |
| [1100](https://github.com/Timerk/Dorbit/actions/runs/51108398573) → [1127](https://github.com/Timerk/Dorbit/actions/runs/51136586952) | 504 / 511 | 481 / 511 | 422 s |
| [1106](https://github.com/Timerk/Dorbit/actions/runs/51112055512) → [1130](https://github.com/Timerk/Dorbit/actions/runs/51142779513) | 507 / 514 | 481 / 514 | 597 s |

Both earlier runs logged successful cache saves. The later runs restored the same Windows key as [main 1126](https://github.com/Timerk/Dorbit/actions/runs/51136181691). Relative to that snapshot, the 30 and 33 unmatched resources were alien PNGs and GLBs. Relative to each earlier branch snapshot, **only seven sector PNGs were new**. A matching earlier cache could have avoided the repeated alien imports.

At sampling, [cache usage](https://api.github.com/repos/Timerk/Dorbit/actions/cache/usage) was 10.36 billion bytes in 19 entries with a [configured 10 GB limit](https://api.github.com/repos/Timerk/Dorbit/actions/cache/storage-limit). [The cache inventory](https://api.github.com/repos/Timerk/Dorbit/actions/caches) showed about 577 MB per current import entry for Windows, Linux and Web, plus a 1.28 GB Web template archive. GitHub [scopes PR caches to the merge ref and evicts entries under pressure](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching). The snapshot cannot establish why either earlier key was unavailable.

1. Log the requested and restored keys, resource classes missed, bytes and time spent importing. Check retention across base updates. First try caching just the two extracted Web templates with verified digests instead of keeping the full archive. [Web setup](../../.github/workflows/web-pages.yml) extracts only those two. Keep the upstream archive checksum on misses and verify the extracted bytes on hits.
2. Trial a separate immutable cache for alien outputs, keyed by OS, engine, context and the subset's dependency fingerprints. Keep only the remaining outputs in the general cache. Reuse the existing output-hash checks, publish only after success, and keep the mandatory editor import. Test a base update adding sector textures, a changed alien, a changed hook and corrupted outputs. Track restore time and total bytes as well as hits.
3. For scale, if only runs 1127 and 1130 had imported in 240 s per OS or less with the proposed schedule, p90 would be 1,028 s, down 33.1%. This is a sensitivity test. Moving just two samples changes the fifth-slowest observation considerably.

A separate issue affected [1070](https://github.com/Timerk/Dorbit/actions/runs/51073591991) and [1073](https://github.com/Timerk/Dorbit/actions/runs/51079316030). Both restored a fallback but accepted zero of 489 resources. Versus [1065](https://github.com/Timerk/Dorbit/actions/runs/51069325426), 488 individual fingerprints matched. The [new shader global](https://github.com/Timerk/Dorbit/commit/92a84aa14fd2fce746aac80e3305651a3fbfdbf1) changed the project context, which rejects all old entries. Before considering a narrow exception, compare clean and seeded generated resources on both OSes with [the real-engine cache test](../../tests/import_cache_godot_test.py). Keep unknown setting changes invalidating and [threaded imports disabled](../../project.godot) because of the recorded font crash.

## Other waits and runner usage

- **Browser build.** I matched [Web](../../.github/workflows/web-pages.yml) runs by PR head SHA, event and creation within 60 s. All 49 succeeded. Web finished later than required validation once, rising to 15 times under the two-phase estimate. Waiting for both still gives an 11m 45s median. Shader recording alone took a median 520 s. [The recorder](../../tools/web_shaders.mjs) combines three first visits with extension and flight checks. Instrument each load and retry before trying independent captures. Keep the union of programs and all three loads.
- **Compute.** The two phases project 29.7% fewer summed validation runner seconds. Including Web, that becomes 22.6% (125,672 → 97,282 runner seconds across the 49 PRs). Reaching 30% on that broader measure needs another 190 runner seconds per PR on average. Also, 15 cancelled validations used 291 platform runner-minutes outside this calculation. Keep [same-PR cancellation](../../.github/workflows/validate.yml) and batch rapid follow-up pushes where practical.
- **Main.** The 16 successful pushes had a median 17m 56s to workflow completion including release. Keeping each observed release delay projects 12m 12s. Four failed pushes are excluded. Preserve the [staged Linux revision](../../tools/deploy-server.sh), [packaged Windows checks](../../tools/dev.ps1), paired artifacts, matching attempt and provenance. [Preview](../../.github/workflows/preview.yml) and manual deployment have separate triggers and are outside the estimates.
- **Failure feedback.** In [1071](https://github.com/Timerk/Dorbit/actions/runs/51078352754) and [1082](https://github.com/Timerk/Dorbit/actions/runs/51093373747) the first failed command timing appeared 770 and 390 s before workflow completion. Annotate failures immediately from completed groups while letting the rest report. [1093](https://github.com/Timerk/Dorbit/actions/runs/51103862133) failed a packaged asset check, a reason to retain export verification.

## Hosted decision and fallback

1. On a trial branch, compare the current schedule and the two phases on the same SHA, runner labels and warm inputs. Alternate order for at least ten paired runs, then exercise a genuinely changed asset and a cold context. Keep PR-only artifacts separate from release publishers. Compare full command multisets with arguments, group ordering within restart sequences, per-group durations, missed deadlines, peak memory, results and platform finish times. Retain all failures in the trial record.
2. Before widening use, require a median at most 70% of the paired control, no missing checks, no new failures or timeout regressions, and no increase in p90. Recheck across at least 50 full PRs with warm and slow imports reported separately. Track a separate 30% p90 target of 1,075.9 s. Restore two workers and the original order if reliability regresses. Keep local defaults unchanged.
3. If four processes contend, test two runners per OS with two workers each. Assign whole groups greedily to the lighter shard by historical weight. Model each shard with its own checkout and import in parallel, then charge one full packaging tail and 60 s extra per OS for skew, coordination and transfer. With 10% slower groups this costs about **25% more** validation runner time. With 20% slowdown it misses the median target. Check [account concurrency limits](https://docs.github.com/en/actions/reference/limits) before trying this during busy periods.
4. For that fallback, use restore-only shards on the same SHA, isolated workspaces, [matrix fail-fast disabled](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idstrategyfail-fast) and one publisher per platform after both pass. Measure any extra staging or handoff against the 60 s allowance. Do not assume a third cold import fits. Preserve the exact `windows` and `linux-server` check names and the successful-attempt mapping in [ci-deploy.py](../../tools/ci-deploy.py). Use [explicit dependency checks](https://docs.github.com/en/pull-requests/how-tos/merge-and-close-pull-requests/troubleshooting-required-status-checks#handling-skipped-but-required-checks) with `always()` so a failed, missing or skipped shard cannot silently pass. Permit only the existing classified docs skip. Retest cancellation, partial reruns, preview isolation and package failures.

## Reproducing the estimate

Use GitHub's [workflow runs and logs](https://docs.github.com/en/rest/actions/workflow-runs) and [workflow jobs](https://docs.github.com/en/rest/actions/workflow-jobs) for `Timerk/Dorbit`, workflow `validate.yml`. Filter the stated run-number intervals to `pull_request`, `success`, attempt 1. Use job `completed_at` minus run `created_at` for platform finish. Extract the first editor import, the suite elapsed line and every preceding test command's `TIMING` duration from each platform log. The 49 runs contain 5,598 Windows and 4,811 Linux command timings.

I grouped test basenames using the reviewed manifest, summing repeated invocations and treating unknown branch-only scripts as separate groups. For sorting I froze each OS's group medians from 20 earlier successful PRs in [1032](https://github.com/Timerk/Dorbit/actions/runs/50807654460)–[1061](https://github.com/Timerk/Dorbit/actions/runs/51053639964), with 15 s for unseen groups and alphabetical ties. For each run, assign the next group to the first free worker using that run's actual duration. With two workers in original manifest order, the median absolute suite replay errors were 0.25 s on Windows and 0.07 s on Linux. That checks the reconstruction only. Extra workers, host load, timing-dependent failures and cache retention remain uncertain.

<details>
<summary>Per-run measurements and sensitivity calculation in seconds</summary>

For each OS, fixed time is the observed platform finish minus its suite plus the longer of the two first-phase groups. The four-worker column is the simulated duration of the remaining groups before slowdown. To reproduce the proposal, take the larger OS value of `fixed + 1.20 × four-worker` for each row, then the median or the 45th smallest value for nearest-rank p90. Web is measured from validation creation to the paired Web run's update time. Only fixed and four-worker columns are derived model inputs.

| Run | Required | Web | Win import | Win suite | Win fixed | Win four-worker | Linux import | Linux suite | Linux fixed | Linux four-worker |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [1063](https://github.com/Timerk/Dorbit/actions/runs/51066192374) | 872 | 609 | 10.72 | 715.71 | 202.02 | 319.56 | 10.00 | 546.17 | 209.38 | 246.16 |
| [1066](https://github.com/Timerk/Dorbit/actions/runs/51069513683) | 1051 | 496 | 12.36 | 859.72 | 239.19 | 385.57 | 14.00 | 569.52 | 235.78 | 256.34 |
| [1067](https://github.com/Timerk/Dorbit/actions/runs/51070069942) | 1022 | 630 | 10.85 | 845.14 | 224.71 | 379.72 | 8.00 | 517.12 | 221.77 | 232.07 |
| [1068](https://github.com/Timerk/Dorbit/actions/runs/51071260182) | 988 | 622 | 10.55 | 836.49 | 199.29 | 376.33 | 9.00 | 627.04 | 213.15 | 284.80 |
| [1070](https://github.com/Timerk/Dorbit/actions/runs/51073591991) | 1537 | 1800 | 681.01 | 610.98 | 852.02 | 274.40 | 805.00 | 536.53 | 1043.71 | 241.68 |
| [1073](https://github.com/Timerk/Dorbit/actions/runs/51079316030) | 2129 | 675 | 1161.61 | 818.35 | 1357.86 | 366.87 | 1146.00 | 636.47 | 1366.97 | 288.42 |
| [1074](https://github.com/Timerk/Dorbit/actions/runs/51087271857) | 866 | 717 | 8.89 | 725.00 | 187.01 | 324.99 | 6.00 | 557.19 | 203.46 | 250.81 |
| [1076](https://github.com/Timerk/Dorbit/actions/runs/51087495789) | 1031 | 506 | 10.78 | 860.79 | 218.77 | 385.05 | 7.00 | 551.68 | 218.78 | 248.61 |
| [1078](https://github.com/Timerk/Dorbit/actions/runs/51091879976) | 1095 | 709 | 11.33 | 871.27 | 272.08 | 391.15 | 8.00 | 555.94 | 237.80 | 250.85 |
| [1079](https://github.com/Timerk/Dorbit/actions/runs/51092407373) | 887 | 644 | 9.88 | 722.21 | 210.26 | 324.47 | 9.00 | 639.96 | 237.04 | 289.62 |
| [1084](https://github.com/Timerk/Dorbit/actions/runs/51096606369) | 1038 | 682 | 11.21 | 858.65 | 227.24 | 385.21 | 8.00 | 640.15 | 230.92 | 290.42 |
| [1085](https://github.com/Timerk/Dorbit/actions/runs/51096903710) | 1053 | 630 | 19.30 | 859.59 | 241.56 | 386.18 | 8.00 | 557.18 | 228.39 | 251.09 |
| [1086](https://github.com/Timerk/Dorbit/actions/runs/51097660466) | 959 | 699 | 20.09 | 761.20 | 244.92 | 343.92 | 7.00 | 585.28 | 233.03 | 264.75 |
| [1088](https://github.com/Timerk/Dorbit/actions/runs/51100737081) | 805 | 634 | 8.59 | 651.20 | 177.68 | 292.45 | 6.00 | 629.34 | 220.67 | 286.02 |
| [1090](https://github.com/Timerk/Dorbit/actions/runs/51103328261) | 1060 | 668 | 12.00 | 868.55 | 239.35 | 392.13 | 7.00 | 576.63 | 279.55 | 259.62 |
| [1092](https://github.com/Timerk/Dorbit/actions/runs/51103767311) | 1037 | 649 | 11.69 | 851.50 | 233.71 | 381.96 | 7.00 | 516.69 | 211.32 | 231.86 |
| [1095](https://github.com/Timerk/Dorbit/actions/runs/51103979068) | 807 | 613 | 7.28 | 623.46 | 196.43 | 280.39 | 9.00 | 628.90 | 223.12 | 285.30 |
| [1096](https://github.com/Timerk/Dorbit/actions/runs/51105512262) | 911 | 646 | 10.28 | 735.00 | 222.08 | 329.90 | 7.00 | 554.36 | 250.50 | 249.96 |
| [1099](https://github.com/Timerk/Dorbit/actions/runs/51107963672) | 936 | 648 | 9.44 | 755.22 | 226.98 | 337.25 | 9.00 | 566.55 | 259.53 | 255.43 |
| [1100](https://github.com/Timerk/Dorbit/actions/runs/51108398573) | 1548 | 967 | 441.62 | 912.02 | 685.34 | 407.04 | 324.00 | 575.42 | 579.72 | 261.35 |
| [1102](https://github.com/Timerk/Dorbit/actions/runs/51108479909) | 859 | 637 | 9.05 | 710.40 | 194.30 | 319.90 | 6.00 | 551.85 | 212.70 | 248.44 |
| [1103](https://github.com/Timerk/Dorbit/actions/runs/51108659634) | 1077 | 271 | 19.01 | 863.18 | 261.61 | 388.36 | 9.00 | 626.47 | 237.64 | 284.53 |
| [1104](https://github.com/Timerk/Dorbit/actions/runs/51109619363) | 1076 | 622 | 11.61 | 898.92 | 226.44 | 402.51 | 8.00 | 673.80 | 239.11 | 304.54 |
| [1106](https://github.com/Timerk/Dorbit/actions/runs/51112055512) | 1880 | 1090 | 615.84 | 1037.87 | 893.72 | 459.81 | 549.00 | 764.33 | 826.83 | 350.52 |
| [1107](https://github.com/Timerk/Dorbit/actions/runs/51112085635) | 1024 | 612 | 10.58 | 853.16 | 219.04 | 384.17 | 7.00 | 551.96 | 221.25 | 248.46 |
| [1108](https://github.com/Timerk/Dorbit/actions/runs/51112981633) | 882 | 627 | 11.55 | 717.48 | 210.72 | 321.75 | 6.00 | 554.62 | 212.05 | 249.75 |
| [1109](https://github.com/Timerk/Dorbit/actions/runs/51114258905) | 1098 | 634 | 11.71 | 907.16 | 240.59 | 406.82 | 8.00 | 558.15 | 239.47 | 251.84 |
| [1111](https://github.com/Timerk/Dorbit/actions/runs/51116581731) | 856 | 650 | 9.42 | 711.69 | 190.12 | 319.73 | 6.00 | 508.37 | 193.44 | 229.01 |
| [1113](https://github.com/Timerk/Dorbit/actions/runs/51118237931) | 896 | 725 | 10.82 | 718.91 | 222.72 | 323.67 | 12.00 | 553.21 | 255.43 | 250.16 |
| [1114](https://github.com/Timerk/Dorbit/actions/runs/51118901826) | 895 | 689 | 10.15 | 737.87 | 203.47 | 333.82 | 8.00 | 525.55 | 202.25 | 237.10 |
| [1116](https://github.com/Timerk/Dorbit/actions/runs/51121158734) | 1057 | 577 | 18.83 | 880.31 | 225.58 | 396.17 | 7.00 | 636.59 | 232.76 | 288.49 |
| [1120](https://github.com/Timerk/Dorbit/actions/runs/51125151352) | 1014 | 284 | 11.30 | 844.96 | 217.14 | 379.78 | 7.00 | 509.28 | 253.81 | 229.32 |
| [1122](https://github.com/Timerk/Dorbit/actions/runs/51127083280) | 1068 | 693 | 11.50 | 886.25 | 230.07 | 398.92 | 7.00 | 526.07 | 222.84 | 238.06 |
| [1125](https://github.com/Timerk/Dorbit/actions/runs/51131411822) | 1106 | 404 | 12.82 | 908.34 | 246.68 | 407.41 | 8.00 | 516.95 | 210.75 | 232.92 |
| [1127](https://github.com/Timerk/Dorbit/actions/runs/51136586952) | 1487 | 625 | 421.75 | 895.28 | 640.57 | 399.22 | 403.00 | 658.39 | 627.73 | 297.99 |
| [1128](https://github.com/Timerk/Dorbit/actions/runs/51139825465) | 1100 | 375 | 12.18 | 918.92 | 230.49 | 410.88 | 9.00 | 671.04 | 257.03 | 305.51 |
| [1130](https://github.com/Timerk/Dorbit/actions/runs/51142779513) | 1818 | 803 | 597.05 | 1039.38 | 831.26 | 461.56 | 588.00 | 797.00 | 827.16 | 366.27 |
| [1131](https://github.com/Timerk/Dorbit/actions/runs/51147485168) | 1102 | 430 | 11.60 | 920.77 | 232.80 | 413.06 | 9.00 | 673.26 | 277.98 | 304.48 |
| [1133](https://github.com/Timerk/Dorbit/actions/runs/51149881074) | 1076 | 591 | 101.72 | 775.70 | 349.72 | 346.47 | 117.00 | 653.77 | 383.90 | 298.57 |
| [1134](https://github.com/Timerk/Dorbit/actions/runs/51159857877) | 1256 | 406 | 12.04 | 1057.68 | 250.14 | 470.08 | 10.00 | 771.12 | 253.08 | 354.34 |
| [1136](https://github.com/Timerk/Dorbit/actions/runs/51161809097) | 974 | 367 | 9.42 | 754.64 | 217.85 | 336.97 | 7.00 | 768.28 | 253.75 | 353.21 |
| [1137](https://github.com/Timerk/Dorbit/actions/runs/51165819229) | 1080 | 305 | 12.39 | 888.98 | 239.51 | 397.67 | 11.00 | 659.54 | 257.31 | 301.26 |
| [1139](https://github.com/Timerk/Dorbit/actions/runs/51169544052) | 1271 | 692 | 13.92 | 1075.89 | 247.16 | 479.59 | 10.00 | 783.50 | 270.90 | 359.94 |
| [1140](https://github.com/Timerk/Dorbit/actions/runs/51170191766) | 995 | 442 | 8.29 | 762.65 | 190.02 | 340.96 | 12.00 | 792.82 | 251.24 | 363.97 |
| [1141](https://github.com/Timerk/Dorbit/actions/runs/51173634784) | 988 | 361 | 9.24 | 825.01 | 210.77 | 368.44 | 10.00 | 665.24 | 234.41 | 303.67 |
| [1143](https://github.com/Timerk/Dorbit/actions/runs/51174400933) | 1084 | 603 | 12.00 | 899.61 | 233.44 | 401.57 | 10.00 | 809.05 | 255.10 | 371.91 |
| [1144](https://github.com/Timerk/Dorbit/actions/runs/51174420316) | 1304 | 666 | 14.45 | 1094.12 | 262.78 | 487.37 | 9.00 | 786.44 | 241.41 | 361.16 |
| [1145](https://github.com/Timerk/Dorbit/actions/runs/51174958911) | 903 | 662 | 9.59 | 754.04 | 196.79 | 335.32 | 8.00 | 656.55 | 235.54 | 299.86 |
| [1150](https://github.com/Timerk/Dorbit/actions/runs/51179297557) | 1326 | 607 | 12.17 | 1107.53 | 271.68 | 492.77 | 9.00 | 788.21 | 256.09 | 362.19 |

</details>

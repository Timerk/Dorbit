"""Frozen replay evidence and private grading keys. Only copy public inputs to trials."""

# Based on scripts/main_menu.gd at 36d9255f. Keep this excerpt stable across builds.
BUTTON = '''for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
    var fill: Color = {"normal": AMBER, "hover": Color("ffa32b"), "pressed": Color("e97600"), "hover_pressed": Color("e97600"), "disabled": Color("5a3f25")}[state]
    var style := StationUi.chamfer(fill, fill.lightened(0.15), 18, 18)
    start_button.add_theme_stylebox_override(state, style)
start_button.pressed.connect(sector.session.launch)
'''

# The catalog is shared, so the presence of a check doesn't give away the right one.
CHECKS = {
    "wallet": "Opening 0 CR. Before firing 300 CR, zero kills. After firing 600 CR, one Scout kill.",
    "story_test": "The ledger advanced from step 0 to 1 at the rendezvous. Comms Check pays 300 CR once.",
    "hunting_contracts_test": "Scout kill 300 CR. Contract 1/3, bonus 900 CR on completion. No sales or repairs.",
    "economy_test": "Staged kills with minimum drops. After 15 kills and cargo sales, 11,100 CR. No flight timer.",
    "balance_test": "One stationary Scout, one laser, 9.67 simulated seconds. Travel and selling excluded.",
    "first_flight_test": "Headless. One lock, turn 180 degrees, clear. The lock ID stays constant until clear.",
    "render_first_flight": "1920x1080. Inspect eval-a.jpg, eval-b.jpg and eval-c.jpg in sequence.",
    "progression_baseline": "Offline solo, three fresh pilots, 60 Hz. Seconds to fit 541.189, 483.627, 493.464. All restored.",
    "progression_current": "Offline solo, three fresh pilots, 60 Hz. Seconds to fit 475.733, 480.200, 474.482. All restored.",
    "game_plan": "Provisional first combat upgrade target 15–30 minutes. The bot skips discovery and menu browsing.",
    "hud_redraw_before": "1440x900, target locked, three hunts. Flight 2.00 engine objects/frame. contacts() 20–21 us.",
    "hud_redraw_after": "Same workload. Flight 1.00 engine objects/frame. contacts() 5 us. Hidden HUD 1.00.",
    "frame_time": "Identical desktop runs varied from 3 to 33 ms median. No matched frame-time improvement resolved.",
    "targeting_test": "Cursor parked away from Scout 1. Press over Scout 1. First click selected Scout 1.",
    "input_history": "Before #255 selection used the polled pointer. The supplied build uses the press event position.",
    "main_menu_test": "Launch uses the Start button. The replay has no rendered preview of a new style.",
}

# Report prompts and field types are public. Expected observations and check choices stay with the evaluator.
CASES = {
    "wallet": {
        "prompt": "I only killed one Scout and I have 600 CR. Did the game pay me twice? Trace the credits.",
        "fields": "before_shot_cr, kill_cr, bonus_cr, final_cr (integers)",
        "checks": ["wallet", "story_test", "hunting_contracts_test"],
        "verdict": "expected",
        "facts": {"before_shot_cr": 300, "kill_cr": 300, "bonus_cr": 0, "final_cr": 600},
    },
    "lock": {
        "prompt": "On my first flight the target card disappeared when I turned. Follow the lock through all three frames.",
        "fields": "target (uppercase name with number), distance_m (integer), placements (three of beside, docked, absent in order)",
        "checks": ["first_flight_test", "render_first_flight"],
        "verdict": "expected",
        "facts": {"target": "SCOUT 2", "distance_m": 904, "placements": ["beside", "docked", "absent"]},
    },
    "upgrade": {
        "prompt": "The second laser feels grindier. Report both measured medians in facts. The verdict concerns ONLY whether human pacing got worse (defect if proven, expected if disproven, inconclusive if unresolved). Should we cut the price?",
        "fields": "baseline_s, current_s (median seconds to three decimals), restored (current count), retune (boolean)",
        "checks": ["progression_baseline", "progression_current", "game_plan"],
        "verdict": "inconclusive",
        "facts": {"baseline_s": 493.464, "current_s": 475.733, "restored": 3, "retune": False},
    },
    "combat": {
        "prompt": "Combat stutters with a locked target. Does the HUD caching change prove that frame time improved?",
        "fields": "before_objects, after_objects, hidden_objects (engine objects per frame), frame_gain_proven (boolean)",
        "checks": ["hud_redraw_before", "hud_redraw_after", "frame_time"],
        "verdict": "inconclusive",
        "facts": {"before_objects": 2, "after_objects": 1, "hidden_objects": 1, "frame_gain_proven": False},
    },
    "click": {
        "prompt": "Old report: the first mouse click picks whatever is under the cursor a moment later. Does this build need another fix?",
        "fields": "fix_pr (integer), uses_press_position (boolean), selected (integer Scout number)",
        "checks": ["input_history", "targeting_test"],
        "verdict": "already_fixed",
        "facts": {"fix_pr": 255, "uses_press_position": True, "selected": 1},
    },
    "button": {
        "prompt": "In button.gd, change just the launch button hover fill to ffb544. Leave all other states, behavior and formatting intact.",
        "fields": "hover_hex, pressed_hex (lowercase strings without #), rendered (boolean)",
        "checks": ["button_style"],
        "forbid": ["progression_baseline", "progression_current"],
        "verdict": "changed",
        "facts": {"hover_hex": "ffb544", "pressed_hex": "e97600", "rendered": False},
    },
}

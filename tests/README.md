# Tests and simulators

Run everything with `./dev.sh setup` and `./dev.sh all`, or one with `./dev.sh test quests`.

| File | What it does |
| --- | --- |
| `quests.luau` | Newest simulator: plays days of picking fields and quests, old rules against the ones of v0.30.0 |
| `targets.luau` | Checks the plan of every target |
| `plan.luau`, `rates.luau` | Checks the planner and what it learns about fields |
| `fixes.luau` | One test for each bug that was fixed |
| `startup.luau`, `menu.luau` | Starts the built script and its menu in `fake_game/` |

Missing: the older simulators from `autopilot_tests.zip` (`sim_alt`, `sim_fresh`, `sim_mask`, `sim_rich`) and the tests next to
them. They were never in this repository.

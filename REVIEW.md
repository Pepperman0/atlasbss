# Overnight review, 2-3 January 2027

Reviewed code: v0.30.0 (branch `autopilot-v0.30.0`, not released), merged into this branch.

## Checklist
- [x] Step 0: setup, tests, permissions
- [ ] Step 1: what should happen
- [ ] Step 2: the whole codebase
- [ ] Step 3: blockades, limits and timers
- [ ] Step 4: targets (Tad, Blue, Fuzzy, Guiding, Tide, Red, White)
- [ ] Step 5: fixes
- [ ] Step 6: simulation

**Next:** wait for the answer about v0.29.3 (ready in /home/claude/work/rel, not pushed). Without one it stays unreleased. Then finish the simulator in `tests/sim`, Step 3 table, Step 4.

## Decisions
- Reviewed v0.30.0 and not v0.29.2, because it was written for the four known problems. It was merged into `overnight-review`, every fix is its own commit on top.
- 23:24, from you: only push what has solid proof tonight. Only PROVEN code fixes are pushed, everything else stays a proposal in this file.
- Reddit is blocked, so it's skipped.
- `autopilot_tests.zip` wasn't available. Only `tests/quests.luau` is reused, the full simulator is new.

## Issues and PRs
- 23:20: no open issues or PRs. PR 1 (gongon6767) was already merged.

## Findings

Each one has a test in `tests/fixes.luau` that failed before the fix. None of them ran in the real game.

1. PROVEN, high, Red and White Main: the first egg in a new slot turned the switched hive back to blue. The level 1 bee pulled the average under 18 or 20, and a red hive has 3 more slots than a blue one. `init.luau` CanSwitch.
2. PROVEN, medium, every target: treats for levels could spend 1% of the budget out of "Never Spend Below". `tasks/main/hive.luau`.
3. PROVEN, medium, Tad, Blue, Fuzzy, Tide, Red, White: a full hive with under 5 mythic bees went back to the growing plan after a rejoin and rolled new helpers away again. `plan.luau` SetPhase.
4. PROVEN, medium, Blue Main and Tide: Tabby Bee counted as spare, although their Furry Friends combo needs it. `plan.luau` GetSpareBees.
5. PROVEN, medium, early accounts: red gear was saved for behind a closed Red HQ. The code looked for a gate called "Red HQ Gate_2", but both gates are called "Red HQ Gate" in the game. `shop.luau`.
6. PROVEN, medium, every target: memory matches cost 25k to 25M honey and ignored "Never Spend Below". `features/toys.luau`.
7. PROVEN, high, new accounts: jump shortcuts go up 8 to 19 studs, 55 jump power gets about 7.7 studs up at normal gravity. Reported by you. `jump_limits.luau`. Needs an in-game check.

## File list

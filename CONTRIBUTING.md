# Contributing

## Autopilot (this fork)

Everyone can help with autopilot. Open pull requests against the `autopilot` branch of `Pepperman0/atlasbss`.

The most useful things right now:

- **Reports from real accounts**, above all new, red, white and late ones. Turn on Data Reports, let it run for a few hours and attach the file to an issue. Check it first, it lists your bees and items.
- **Screenshots** of the Autopilot tab when something is cut off or unclear.
- **Fixes.** `src/features/autopilot` has the planner, `targets.luau` has everything that differs between targets, and `limits.luau` decides what may be spent or replaced.

Rules for changes:

- Nothing may spend Robux or trade.
- Everything that spends an item or replaces a bee has to ask `limits.luau` first.
- Say what a number comes from: the game files, a guide, a test in game or a guess.
- Run `lune run .vscode/build.luau` and the type check before you open a pull request. Don't commit `release/`, that's built for every release.

Changes that help everyone and have nothing to do with autopilot belong in the [original Atlas](https://github.com/Chris12089/atlasbss). The rest of this page is about that project.

## Use of generative AI

I allow PRs fully generated with an LLM but it does not guarantee that they will be merged or credited.

I may decline a PR, request changes, or close it and add the idea myself. If I rewrite it from scratch, I may commit it without crediting you. If the final commit still has a lot of code from your submission, I will credit you for it.

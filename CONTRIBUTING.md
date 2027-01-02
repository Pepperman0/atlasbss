# Contributing

Anyone can help, and you don't need to code.

**Found a problem or have an idea?** Open an issue. A screenshot or a data report helps a lot. Never post your webhook link, cookie or password.

**Want to change code?** Open a pull request against the `autopilot` branch and say what you changed and if you tested it. AI-written code is fine.

## Setting up

You need Git. On Windows, run these in Git Bash, which comes with it.

```bash
git clone --branch autopilot https://github.com/Pepperman0/atlasbss-autopilot
cd atlasbss-autopilot
./dev.sh setup
```

That downloads everything for your system into `.tools`, and nothing gets installed on your computer.

| Command | What it does |
| --- | --- |
| `./dev.sh all` | Builds, checks and tests everything. Run this before a pull request. |
| `./dev.sh build` | Only builds `dist/script.luau` |
| `./dev.sh test fixes` | Runs one test from `tests/`, or all of them without a name |
| `./dev.sh check` | Checks the formatting and types |
| `./dev.sh format` | Fixes the formatting |

The tests start the script in a fake game, so you don't need Roblox for them. They can't tell if something works in the real game.

**Try it in the real game:** copy `dist/script.luau` into your executor's workspace folder and run `loadstring(readfile("script.luau"))()`. Use an account you can afford to lose.

**Fixed a bug?** Add a test to `tests/fixes.luau` that fails without your fix.

**Where things are:** decisions are in `src/features/autopilot`, what the character does is in `src/tasks/main`, the menu is `src/ui_schema/12.autopilot.luau`, and the game's own code to look things up in is in `bss`.

## Rules

1. No spending Robux and no trading.
2. Don't get around the player's limits or protected bees (`limits.luau`).
3. Don't commit the `release/` folder. Releases and [version numbers](CHANGELOG.md) are made by the maintainer.

Merged work keeps your name on it and is under the same [license](LICENSE) as the rest.

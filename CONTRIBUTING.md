# Contributing to Atlas Autopilot

Thanks for helping. You don't need to write code: a report from a real account often helps more than a pull request.

## Where things go

| You have | Do this |
| --- | --- |
| A problem or a wrong decision | Open an issue with the report file |
| An idea | Open an issue and say which accounts it helps |
| A small fix | Open a pull request |
| A big change or a new target | Open an issue first, so nobody does the work twice |
| Something for Atlas that isn't about autopilot | Send it to the [original Atlas](https://github.com/Chris12089/atlasbss) |

## Reporting a problem

1. Check the [known issues](AUTOPILOT.md#known-issues) and the open issues.
2. Update to the newest release by rejoining. It may be fixed already.
3. Add your Discord webhook in the **Webhook** tab. Then turn on **Data Reports** in **Advanced**, let it run for two hours and press **Send Report Now**.
4. Open an issue with the file, the release number, what happened and what you expected.

Look through the file before you share it. It lists your bees, items and honey. **Never post your webhook link, cookie or password.** Anyone with the webhook link can post in your Discord channel.

Reports from new, red, white and late accounts are the most useful, because those have only been simulated.

## Pull requests

1. Fork the repo and branch off `autopilot`.
2. Make one change per pull request. Small ones get looked at first.
3. Run the checks below.
4. Open it against `autopilot` and fill in the template.

### Rules that always apply

- **No Robux and no trading**, not even behind a setting.
- **Ask `limits.luau` first** before anything is spent or a bee is replaced. What a player protects stays protected.
- **Nothing happens before Start.** Until then autopilot only farms.
- **Nothing is sent anywhere** except to the player's own webhook.
- **Keep it light.** Many alts run on cloud phones, so no heavy work in loops that run all the time.
- **Say where numbers come from:** the game files, a guide, a test in game or a guess. Don't present a guess as a fact.
- **Say what you tested.** "Not tested in game" is fine, hiding it isn't.

### Checks

You need [lune](https://github.com/lune-org/lune), [darklua](https://github.com/seaofvoices/darklua), [StyLua](https://github.com/JohnnyMorganz/StyLua) and [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp).

```sh
stylua --check src/
lune run .vscode/build.luau
curl -fsSL -o /tmp/roblox.d.luau https://luau-lsp.pages.dev/type-definitions/globalTypes.PluginSecurity.d.luau
luau-lsp analyze --settings=.vscode/settings.json --sourcemap=bss/sourcemap.json --definitions:@roblox=/tmp/roblox.d.luau src/
```

The type check can list `ClickButton2` and `QualityLevel`. Those come from the Roblox type file and were there before, anything else is new.

The build writes `dist/script.luau`, which you can run to test your change. Don't commit `release/`, it's only built for a release.

### Where the code is

| File in `src/features/autopilot` | What it does |
| --- | --- |
| `targets.luau` | Everything that differs between targets |
| `plan.luau` | Which bees, gear and crafts come next |
| `model.luau` | What bees and gear are worth |
| `limits.luau` | What may be spent or replaced |
| `init.luau` | Puts it all together and picks the field |
| `telemetry.luau` | The data report |

The tab itself is in `src/ui_schema/12.autopilot.luau`.

## AI-written code

It's allowed. You still have to understand it, test it and answer questions about it. Say in the pull request that you used it.

## Merging and credit

A pull request can be changed, declined or rebuilt in another way. Merged work keeps your name on the commit.

By contributing you agree that your work is under the [AGPL-3.0-only license](LICENSE).

## Be decent

Be friendly and stick to the topic. Don't ask for or share accounts, and don't post anything that harms other players. Issues and comments that do get closed.

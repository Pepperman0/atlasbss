> [!NOTE]
> **Autopilot makes its own decisions.** It does what it thinks is best for your account, which won't always be the fastest or best possible way to reach a goal. Expect it to sometimes do things differently than you would.

<div align="center">
  <h1><img src=".github/assets/windy.png" alt="" width="64" valign="middle" /> Atlas Autopilot</h1>
  <p><strong>Runs a whole Bee Swarm Simulator account by itself, from a new hive to a finished alt or main.</strong></p>
  <p>
    <a href="AUTOPILOT.md">Guide</a> ·
    <a href="AUTOPILOT.md#known-issues">Known issues</a> ·
    <a href="CONTRIBUTING.md">Contributing</a> ·
    <a href="https://github.com/Pepperman0/atlasbss-autopilot/issues">Report a problem</a>
  </p>
  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0--only-blue.svg" alt="License: AGPL-3.0-only" /></a>
    <img src="https://img.shields.io/badge/status-testing-orange.svg" alt="Status: testing" />
  </p>
</div>

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Pepperman0/atlasbss-autopilot/autopilot/release/autopilot.luau"))()
```

> [!WARNING]
> Autopilot is still being tested, and so far only a Tad Alt has run on a real account. Scripts are against the Roblox rules and can get an account banned. Use one you can afford to lose.

## What it does

You pick what the account should become, check the plan and press Start. Until then it only farms.

- **Grows the hive:** hatches, rolls, gifts, levels and mutates bees, and adds slots.
- **Gets the gear:** works out what to buy next, farms the materials and crafts them.
- **Does the quests:** picks fields that help several at once and leaves quests for later when you're too slow for them.
- **Everything else:** mobs, bosses, planters, boosts, star amulets and beequips.
- **Supports your main:** a finished alt follows it and helps in its field.

**Targets:** Blue Main, Tad Alt, Fuzzy Alt, Guiding Alt and Tide Account. Red Main and White Main are experimental.

## You stay in control

- It never spends Robux and never trades.
- You can protect bees, and keep honey, tickets or items.
- Every part can be turned off by itself, and Pause stops everything.
- Reports are off by default and only go to your own Discord webhook.

The [guide](AUTOPILOT.md) explains every setting.

## Always being improved

Autopilot is constantly being worked on, so expect things to change between releases. Rejoining gets you the newest one, and the [changelog](CHANGELOG.md) says what's new. Issues and pull requests are looked at regularly.

## Contributing

Anyone can help, also without code. See [how](CONTRIBUTING.md).

## Credits

Autopilot is a fork of [Atlas BSS](https://github.com/Chris12089/atlasbss) by Chris12089 and its contributors, and everything it does is built on their work. Please don't ask them for help with autopilot. If you only want the normal macro, use the original:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Chris12089/atlasbss/main/script.lua"))()
```

## License

Free and open source under the [AGPL-3.0-only license](LICENSE), the same as Atlas. If you share a changed version, its source has to be open under this license too.

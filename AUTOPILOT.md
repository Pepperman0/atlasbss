# Atlas Autopilot

Autopilot runs a whole Bee Swarm Simulator account by itself: fields, quests, bees, gear, crafting, mobs, planters and treats. You pick what the account should become, check the plan and press Start.

It's a fork of [Atlas BSS](https://github.com/Chris12089/atlasbss) and is still being tested. Read [what hasn't been tested](#what-hasnt-been-tested) before you use it on an account you care about.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Pepperman0/atlasbss-autopilot/autopilot/release/autopilot.luau"))()
```

## Start in 5 steps

1. Run the script and open the **Autopilot** tab.
2. Turn on **Autopilot** in Home. It only farms for now. Nothing is bought, hatched, fed or given away yet.
3. In **Setup**, pick a target, a speed and what may happen to the bees you already have.
4. Read **Check The Plan**. It lists which bees may be replaced and what gets bought first.
5. Press **Start**. Change the target later and it asks you to start again.

If something in the plan looks wrong, go to **Limits** before you press Start.

## Targets

| Target | What you end up with |
| --- | --- |
| Blue Main | A blue hive that earns for itself. Pick this one if you aren't sure. |
| Tad Alt | Supports a blue main with frogs, bubbles and pollination. |
| Fuzzy Alt | Pollinates fields for another account. |
| Guiding Alt | A star amulet with Guiding Star, boosts fields for another account. Pick the field your main uses, the alt stays out of it so the star can land there. |
| Tide Account | A blue hive that gets Tide Popper. |
| Red Main (experimental) | Grows blue first, turns red with the Dark Scythe at level 18. |
| White Main (experimental) | Grows blue first, turns white with the Gummyballer and Coconut Belt at level 20. |

Any account can start, from a new one to a late one. Red and white accounts grow as a blue hive first, because blue earns the most while nobody is playing. Guides say that a red or white hive earns little when you don't play it yourself, so pick Blue Main if it should run alone. Blue mythic bees only get replaced at the switch if you allow it in Limits.

## Bees you already have

| Setting | What it does |
| --- | --- |
| Keep Gifted And Event Bees | The default. Gifted, mutated and event bees you have when you press Start stay. About as fast as the next one in simulations. |
| Only If Needed | Replaces plain bees first. Gifted or event bees outside the plan only go when nothing else is left. |
| Only Use New Slots | Every bee you have stays. By far the slowest. |
| Replace Freely | Replaces everything that the target doesn't use. |

Mythic bees are never replaced, apart from the red or white switch above. You can also lock bee types or single slots.

## Limits

- **Never Spend Below:** honey and tickets that always stay, and items it may never use.
- **Autopilot Doesn't Touch:** turns off whole parts, like planters, stickers or gear.
- **Longest Quest:** collect quests that would take longer than this at your speed wait until you're faster. They're listed in Needs You.
- **Use Ticket Converters:** empties a full bag with spare tickets, once that earns more than the tickets are worth. That takes billions an hour.
- **Print Stickers:** buys a basic egg for the Sticker Printer every hour, once it costs less than 5% of an hour of honey. It only uses basic eggs while this is on.
- **Play Runes:** activates runes that fit your hive combos. Stops once the account makes more than 150m an hour, quests still get them.
- **Pause:** stops everything right away.

It never spends Robux and never trades. No setting changes that.

## Speed

- **Fast:** does everything that helps.
- **Balanced:** plans less often and skips a few extras.
- **Light:** for weak or cloud phones. Less work, 30 FPS, fewer effects and no side activities. You get fewer items, so it should take longer.

## When something goes wrong

- A part that fails six times in a row turns itself off and the rest goes on. It's listed in **Needs You**.
- If a new version doesn't start three times, the next rejoin goes back to the last one that worked.
- **Why Did It Do That** in Home shows the last decisions.

## Reports

Reports are off by default and only go to your own Discord webhook. Your username isn't in them unless you turn that on. They have the bees, items, honey and problems of the last two hours, which is what makes a bug fixable.

Separately from that, Atlas connects to a server run by the original Atlas developer. It's on by default and is used to follow your main and for the honey picture in the webhook. It gets your Roblox user ID, the field you farm, who you follow and the numbers in that picture. Turn off **Enable Websocket** in the Settings tab to stop it. You may have to turn on **Show All Atlas Tabs** in Advanced to see that tab.

To report a problem, open an issue with the report file, the release number from the window title and what you expected to happen.

## What hasn't been tested

Most of this was checked with automatic tests and a simulator built from the game files. Only a Tad Alt has run on a real account.

- **Red and white mains:** the switch from blue has never run in the real game. In the simulator a late account needed about a month for red and over four months for white, and whether they earn more than blue afterwards is unknown.
- **New and late accounts, Fuzzy, Guiding, Tide and Blue Main:** only simulated.
- **The Autopilot tab:** never seen on every screen size. Text could be cut off.
- **Hive combos, borrowed bees, anomalies and runes for quests:** not confirmed in the real game.
- **Gift boxes, the Vicious Bee Claimer, the Sticker Printer and ticket converters:** built from the game files, never seen working in the real game.
- **Time left:** an estimate from simulated accounts. Luck with mythic bees changes it a lot.
- **Going back to the last working version:** tested outside the game only.

## Known issues

- A few quests can't be done automatically. They're in **Needs You**.
- A game update can break single parts until there's a new release.
- Tabs that autopilot manages are hidden while it's on. **Show All Atlas Tabs** in Advanced brings them back, but it can change those settings again.
- Scripts like this are against the Roblox rules. An account can get banned, so use one you can lose.

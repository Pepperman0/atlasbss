# Tools

What Autopilot is built and tested with, for Windows, Mac and Linux. Don't download from here by hand: `./dev.sh setup` on the `autopilot` branch gets the right ones and checks them against `SHA256SUMS`.

These are unchanged downloads from the projects themselves, collected by GitHub Actions. `versions.txt` has the exact versions.

| Tool | Used for | License |
| --- | --- | --- |
| [Lune](https://github.com/lune-org/lune) | Runs the build and the tests | MPL-2.0 |
| [Darklua](https://github.com/seaofvoices/darklua) | Puts all files into one script | MIT |
| [StyLua](https://github.com/JohnnyMorganz/StyLua) | Formatting | MPL-2.0 |
| [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) | Type check, with its Roblox types in `roblox.d.luau` | MIT |

To update one, change its version in `versions.txt` and push. Then copy the new `SHA256SUMS` to `.vscode/tools.sha256` on the `autopilot` branch.

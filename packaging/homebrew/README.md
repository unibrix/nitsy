# Homebrew

`nitsy.rb.template` is the cask. `scripts/release.sh` fills in the version and the DMG's SHA-256, and
`scripts/publish.sh` pushes the result to the tap repository
[unibrix/homebrew-nitsy](https://github.com/unibrix/homebrew-nitsy) as `Casks/nitsy.rb`:

```sh
brew install --cask unibrix/nitsy/nitsy
```

`auto_updates true` tells Homebrew that Nitsy updates itself through Sparkle, so `brew upgrade` leaves it alone
unless run with `--greedy`. `livecheck` reads the same update feed as the app.

## Moving to the official Homebrew Cask repository

Homebrew accepts a cask from the project's author once the repository is at least 30 days old and has 225 stars,
90 forks or 90 watchers (75 stars, 30 forks or 30 watchers when someone else submits it), and the app passes
Gatekeeper, which a notarized release does. Then:

1. Check the cask: `brew audit --new --cask unibrix/nitsy/nitsy` and `brew style --fix`.
2. Open a pull request to [Homebrew/homebrew-cask](https://github.com/Homebrew/homebrew-cask) adding the cask as
   `Casks/n/nitsy.rb`.
3. Once merged, Homebrew's bots follow new versions through `livecheck`. Point the tap at it with a
   `tap_migrations.json` (`{"nitsy": "homebrew/cask"}`), stop pushing to the tap in `scripts/publish.sh`, and
   change the install line in the README and on the website to `brew install --cask nitsy`.

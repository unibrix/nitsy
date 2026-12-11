# Contributing

Thanks for helping. Reports about monitors are as useful as code: DDC behaviour differs between models, docks and
cables, and nobody owns them all.

## Reporting a monitor that does not respond

Open an issue with the **Monitor doesn't respond** template. It asks for:

- the monitor's model, how it is connected (port, dock, adapter) and the Mac;
- the report from **Settings › Advanced › Diagnostics › Copy**;
- if you build from source, the output of `swift run nitsy-cli probe`.

## Working on the code

```sh
swift build                      # debug build of everything
scripts/build-app.sh debug       # build/debug/Nitsy.app
swift test                       # DDCKit against a simulated monitor, NitsyCore's logic
```

Read [ARCHITECTURE.md](ARCHITECTURE.md) first. A few rules the code follows:

- Swift only, Swift 6 language mode with strict concurrency, no warnings.
- No new dependencies without a discussion in an issue first. Sparkle is the only one.
- DDCKit and NitsyCore stay free of AppKit; logic that can be tested without hardware goes into NitsyCore, with tests.
- Every private API is looked up at runtime or linked weakly, and the feature degrades when it is missing.
- Never write to a monitor without a successful read first, and never below its floor automatically.
- After changing any text the app shows, run `scripts/check-localizations.sh` and add the string to every language.
  Machine translation is fine as a start; say so in the pull request so a native speaker can check it.
- UI changes: render the screens with `build/debug/Nitsy.app/Contents/MacOS/Nitsy --render-previews /tmp/previews`
  and attach before and after images to the pull request.

## Pull requests

Every change to `main` goes through a pull request, the maintainer's included; `main` accepts nothing else. Keep
each one small and focused, link the issue it fixes, and say what you tested and on which monitor. CI builds the app,
runs the tests and checks the translations, and the website checks run too; both must pass before a merge.

## Website

The site at [nitsy.app](https://nitsy.app) lives in `website/` and deploys from `main` through GitHub Pages. HTML is
the source of truth; run `python3 website/scripts/check_seo.py` after editing it (the pre-commit hook in `.githooks`
does, once enabled with `git config core.hooksPath .githooks`).

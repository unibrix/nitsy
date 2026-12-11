<!-- AUTO-GENERATED from privacy.html. Do not edit by hand; edit the HTML and run python3 scripts/html_to_md.py. -->

> **Markdown version** of [https://nitsy.app/privacy.html](https://nitsy.app/privacy.html) — a clean, agent-friendly mirror of the HTML page.

# Privacy Policy

Last updated: December 11, 2026

Nitsy is a free, open-source Mac app that controls the brightness of external monitors. This policy covers the app and this website, nitsy.app. The short version: Nitsy has no account and no analytics, and nothing about you or your monitors leaves your Mac. The code is public on [GitHub](https://github.com/unibrix/nitsy), so every statement below can be checked.

## What stays on your Mac

Nitsy keeps its settings on your Mac and nowhere else:

- For each monitor: its name and the identity it reports (from its EDID), its last brightness, the lowest level Nitsy restores, and its timing settings, in `~/Library/Application Support/Nitsy`.
- Your preferences, such as the popup style, how several monitors behave and whether updates are checked automatically, in the app's macOS preferences.

The diagnostics report in Settings › Advanced, and the same lines in macOS's own log, stay on your Mac too. They leave it only if you copy them somewhere yourself, for example into an issue on GitHub.

## Permissions

- **Accessibility** lets Nitsy see the brightness keys. It listens to the system's brightness and media key events only, never to what you type. Without the permission the menu bar sliders still work.
- **Location** is never requested. Automatic brightness by time of day works out sunrise and sunset from your Mac's time zone.
- **Launch at login**, if you turn it on, uses macOS's own login items.

## Update checks

On its second launch, Nitsy asks whether to check for updates automatically; you can change this at any time in Settings › Advanced. When checks are on, Nitsy downloads the update feed at [nitsy.app/appcast.xml](https://nitsy.app/appcast.xml) about once a day. Check Now in Settings › Advanced makes the same request when you choose. The request carries what every web request carries, your IP address, and a user agent naming Nitsy's version. It sends no identifier and no profile of your Mac. When you install an update, Nitsy downloads it from GitHub.

The feed is hosted by GitHub Pages and the downloads by GitHub Releases, so GitHub handles these requests, under the [GitHub Privacy Statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement). We receive no logs of them.

## This website

nitsy.app is a static site hosted by GitHub Pages. It sets no cookies, runs no analytics and loads nothing from other sites; even its font is served from here. GitHub processes your IP address to deliver the pages, under the same GitHub Privacy Statement. If you pick a light or dark theme, the choice is saved in your browser's local storage and is never sent anywhere.

## Others who handle data

- **GitHub** hosts this website, the update feed, the downloads and the source code. [GitHub Privacy Statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)
- **Apple**: the first time you open Nitsy, macOS checks its notarization with Apple. That check is part of macOS. [Apple Privacy Policy](https://www.apple.com/legal/privacy/)
- **Homebrew**, if you install Nitsy with it, has analytics of its own, which you can turn off. [Homebrew's analytics](https://docs.brew.sh/Analytics)

## What we do not collect

- No name, email address, Apple ID or any other personal detail. There is no account.
- No analytics, telemetry, crash reports or advertising identifiers, in the app or on this site.
- Nothing about your monitors, your screens or how you use them.
- We do not sell, rent or share data, because we hold none.

## Deleting your data

Quit Nitsy and move it from Applications to the Trash. To leave nothing behind, also delete:

- `~/Library/Application Support/Nitsy`
- `~/Library/Preferences/app.nitsy.Nitsy.plist`
- `~/Library/Caches/app.nitsy.Nitsy` and `~/Library/HTTPStorages/app.nitsy.Nitsy`, used by the update checks

If you installed Nitsy with Homebrew, `brew uninstall --zap --cask nitsy` removes the app and all of these. To clear the theme choice on this site, clear its site data in your browser.

## Your rights

Data-protection laws such as the GDPR in Europe and the CCPA and CPRA in California give you the right to access, correct and delete personal data about you, and to object to its use. Nitsy and this website collect no personal data about you, so we hold nothing to access, correct or delete.

## Changes to this policy

If Nitsy ever starts handling data differently, this page changes first, with a new date at the top. Every earlier version is in the [page's history on GitHub](https://github.com/unibrix/nitsy/commits/main/website/privacy.html).

## Contact

Nitsy is an open-source project, so questions about privacy, like everything else, go to an [issue on GitHub](https://github.com/unibrix/nitsy/issues). Issues are public: leave personal details out. To report a security problem privately, use [GitHub's private vulnerability reporting](https://github.com/unibrix/nitsy/security/advisories/new).

# nitsy.app

The website and the update feed, plain HTML and CSS with no build step. `.github/workflows/pages.yml` deploys this
folder to GitHub Pages whenever it changes on `main`, leaving out `scripts/`, `tools/` and this README.

```sh
cd website
python3 -m http.server 8000      # then open http://localhost:8000
python3 scripts/check_seo.py     # the SEO rules (standard library only)
python3 scripts/sync_chrome.py   # copies the header and footer from index.html into every page
python3 scripts/html_to_md.py    # Markdown mirrors for AI agents (pip install beautifulsoup4 markdownify)
tools/render_screens.sh           # the app's menu and Settings as WebP screenshots, light and dark (needs cwebp)
tools/capture_popups.sh           # the brightness popups, captured on screen (takes over the main screen ~6 s; needs Screen Recording)
tools/render_og.sh                # the social card, images/og-image.png (headless Chrome, throwaway profile)
```

- HTML is the source of truth. The `*.html.md` mirrors are generated; CI fails when they are stale.
- `appcast.xml` is the update feed every installed copy of Nitsy reads. Only `scripts/release.sh` edits it, and its
  address must never change.
- `CNAME` names the domain; the Pages settings must match it.

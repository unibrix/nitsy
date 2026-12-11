# images/

Everything the pages display is WebP. Exceptions on purpose: `og-image.png` (not every social network accepts
WebP), `favicon.png` and `apple-touch-icon.png` (platform formats), and `logo.png` (schema logo).

| File | Size | Source |
|------|------|--------|
| `favicon.png` | 64x64 | the app icon (`Support/AppIcon.icns`); also the logo in the header |
| `apple-touch-icon.png` | 180x180 | the app icon, full bleed (iOS rounds the corners) |
| `logo.png` | 512x512 | the app icon; referenced by the Organization schema |
| `og-image.png` | 1200x630 | `tools/render_og.sh` from `tools/og-image.html` |
| `popup-banner.webp`, `popup-classic.webp` | 2x | `tools/capture_popups.sh`: the system's own brightness popups, shown on screen over the site's sunrise colours and captured; one image for both themes |
| `menu-*.webp`, `how-*.webp` | 2x | `tools/render_screens.sh`: the app's own menu and Settings, drawn offscreen with sample monitors |

Each screenshot comes as `-light` and `-dark`; the page shows the one matching its theme (`.only-light`,
`.only-dark`), and the Markdown mirrors keep the light one.

Rules: every `<img>` has `alt`, `width` and `height` (the SEO check enforces it). Bump the `?v=` on an image URL
when its content changes; Pages caches images for a week.

#!/usr/bin/env python3
"""Release notes and the Sparkle update feed (website/appcast.xml), for scripts/release.sh. Standard library only.

  appcast.py notes CHANGELOG.md 0.2.0          the version's section of the changelog, as Markdown
  appcast.py latest-build website/appcast.xml  the highest build number in the feed (0 when empty)
  appcast.py add website/appcast.xml --version 0.2.0 --build 2 --url URL --length BYTES \
             --signature EDDSA --notes-file NOTES.md [--minimum-system 13.0]
"""
import argparse
import html
import re
import sys
from datetime import datetime, timezone
from email.utils import format_datetime

MARKER = "<!-- Releases, newest first. scripts/release.sh adds each one below this line. -->"


def notes(changelog: str, version: str) -> str:
    lines, inside = [], False
    for line in open(changelog, encoding="utf-8"):
        if line.startswith("## "):
            if inside:
                break
            inside = line[3:].strip() == version
            continue
        if inside:
            lines.append(line.rstrip("\n"))
    text = "\n".join(lines).strip()
    if not text:
        sys.exit(f"error: no '## {version}' section with text in {changelog}")
    return text


def inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
    return re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", r'<a href="\2">\1</a>', text)


def to_html(markdown: str) -> str:
    """Paragraphs and '- ' lists, which is all the changelog uses."""
    out, paragraph, items = [], [], []

    def flush():
        if paragraph:
            out.append(f"<p>{inline(' '.join(paragraph))}</p>")
            paragraph.clear()
        if items:
            out.append("<ul>" + "".join(f"<li>{inline(item)}</li>" for item in items) + "</ul>")
            items.clear()

    for line in markdown.splitlines():
        stripped = line.strip()
        if not stripped:
            flush()
        elif stripped.startswith(("- ", "* ")):
            if paragraph:
                flush()
            items.append(stripped[2:])
        elif items and line.startswith("  "):
            items[-1] += " " + stripped
        else:
            if items:
                flush()
            paragraph.append(stripped)
    flush()
    return "\n".join(out)


def builds(feed: str) -> list[int]:
    return [int(b) for b in re.findall(r"<sparkle:version>(\d+)</sparkle:version>", open(feed, encoding="utf-8").read())]


def add(args) -> None:
    text = open(args.feed, encoding="utf-8").read()
    if MARKER not in text:
        sys.exit(f"error: {args.feed} lacks the marker line {MARKER}")
    existing = builds(args.feed)
    if existing and args.build <= max(existing):
        sys.exit(f"error: build {args.build} is not higher than {max(existing)}, already in the feed")
    description = to_html(open(args.notes_file, encoding="utf-8").read())
    item = f"""
    <item>
      <title>Nitsy {args.version}</title>
      <pubDate>{format_datetime(datetime.now(timezone.utc))}</pubDate>
      <sparkle:version>{args.build}</sparkle:version>
      <sparkle:shortVersionString>{args.version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{args.minimum_system}</sparkle:minimumSystemVersion>
      <description><![CDATA[
{description}
      ]]></description>
      <enclosure url="{html.escape(args.url)}" length="{args.length}" type="application/octet-stream" sparkle:edSignature="{args.signature}"/>
    </item>"""
    open(args.feed, "w", encoding="utf-8").write(text.replace(MARKER, MARKER + item, 1))
    print(f"Added Nitsy {args.version} ({args.build}) to {args.feed}")


def main() -> None:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("notes")
    p.add_argument("changelog")
    p.add_argument("version")
    p = sub.add_parser("latest-build")
    p.add_argument("feed")
    p = sub.add_parser("add")
    p.add_argument("feed")
    p.add_argument("--version", required=True)
    p.add_argument("--build", type=int, required=True)
    p.add_argument("--url", required=True)
    p.add_argument("--length", type=int, required=True)
    p.add_argument("--signature", required=True)
    p.add_argument("--notes-file", required=True)
    p.add_argument("--minimum-system", default="13.0")
    args = parser.parse_args()
    if args.command == "notes":
        print(notes(args.changelog, args.version))
    elif args.command == "latest-build":
        print(max(builds(args.feed), default=0))
    else:
        add(args)


if __name__ == "__main__":
    main()

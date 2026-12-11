#!/usr/bin/env bash
# Checks the translations in Support/Localization against the code.
#
#   scripts/check-localizations.sh
#
# The Swift compiler lists every string the app shows (SwiftUI text, String(localized:)); each <lang>.lproj must have
# exactly those keys, with the same %@ / %lld placeholders. Exits non-zero on any gap. Builds once into
# .build/l10n (about a minute the first time).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="$ROOT/.build/l10n/strings"
rm -rf "$OUT" && mkdir -p "$OUT"
# The compiler only writes the lists for files it compiles, so the extraction build starts clean each time.
rm -rf "$ROOT/.build/l10n/build"
swift build --scratch-path "$ROOT/.build/l10n/build" --product Nitsy \
  -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$OUT" >/dev/null

for file in Support/Localization/*.lproj/Localizable.strings; do
  plutil -lint -s "$file" || exit 1
done

python3 -I - "$OUT" "$ROOT/Support/Localization" <<'PY'
import glob, json, os, re, sys
extracted, localization = sys.argv[1], sys.argv[2]
code = {}
for path in glob.glob(os.path.join(extracted, "*.stringsdata")):
    data = json.load(open(path))
    for entries in data.get("tables", {}).values():
        for entry in entries:
            code.setdefault(entry["key"], f'{os.path.basename(data["source"])}:{entry["location"]["startingLine"]}')
placeholder = re.compile(r"%(?:@|lld|ld|d|f)")
problems = []
for folder in sorted(glob.glob(os.path.join(localization, "*.lproj"))):
    lang = os.path.basename(folder).removesuffix(".lproj")
    # .strings is an old-style plist; plutil converts it for reading.
    table = json.loads(os.popen(f'plutil -convert json -o - "{folder}/Localizable.strings"').read())
    for key, where in sorted(code.items()):
        if key not in table:
            problems.append(f"{lang}: missing \"{key}\" ({where})")
        elif sorted(placeholder.findall(table[key])) != sorted(placeholder.findall(key)):
            problems.append(f"{lang}: placeholders differ in \"{key}\"")
    for key in sorted(set(table) - set(code)):
        problems.append(f"{lang}: \"{key}\" is no longer in the code")
langs = len(glob.glob(os.path.join(localization, "*.lproj")))
if problems:
    print("\n".join(problems))
    sys.exit(1)
print(f"{len(code)} strings, {langs} languages: complete")
PY

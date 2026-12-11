# Shared by make-dmg.sh and make-background.sh, which set HERE to this folder's parent before sourcing this.

fail() { echo "error: $*" >&2; exit 1; }

# Reads dmg.conf (or DMG_CONF) and sets the defaults used when no app is given.
load_conf() {
  CONF="${DMG_CONF:-$HERE/dmg.conf}"
  [ -f "$CONF" ] || fail "$CONF not found"
  CONF="$(cd "$(dirname "$CONF")" && pwd)/$(basename "$CONF")"
  # shellcheck source=../dmg.conf
  source "$CONF"
  APP_PATH="" APP_NAME="MyApp" APP_VERSION="" APP_ICNS=""
}

# A path from dmg.conf, taken relative to the folder dmg.conf is in.
conf_path() {
  case "$1" in
    /*) printf '%s' "$1" ;;
    *) printf '%s' "$(dirname "$CONF")/$1" ;;
  esac
}

# Sets APP_PATH (absolute), APP_NAME, APP_VERSION and APP_ICNS (the bundle's icon, if any) from an .app.
read_app() {
  [ -d "$1/Contents" ] || fail "$1 is not an app bundle"
  APP_PATH="$(cd "$1" && pwd)"
  APP_NAME="$(basename "$APP_PATH" .app)"
  local plist="$APP_PATH/Contents/Info.plist" icon
  APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null || true)"
  icon="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$plist" 2>/dev/null || true)"
  APP_ICNS=""
  if [ -n "$icon" ] && [ -f "$APP_PATH/Contents/Resources/${icon%.icns}.icns" ]; then
    APP_ICNS="$APP_PATH/Contents/Resources/${icon%.icns}.icns"
  else
    APP_ICNS="$(find "$APP_PATH/Contents/Resources" -maxdepth 1 -name '*.icns' 2>/dev/null | head -n 1 || true)"
  fi
}

# Replaces {app} and {version}. Without a version, " {version}" and "-{version}" disappear along with it.
fill() {
  local text="$1"
  if [ -n "$APP_VERSION" ]; then
    text="${text//"{version}"/$APP_VERSION}"
  else
    text="${text//" {version}"/}"
    text="${text//"-{version}"/}"
    text="${text//"{version}"/}"
  fi
  printf '%s' "${text//"{app}"/$APP_NAME}"
}

# Draws background.png and background@2x.png into the folder $1, plus preview.png when DMG_PREVIEW=1.
draw_background() {
  local name
  for name in WINDOW_WIDTH WINDOW_HEIGHT ICON_SIZE TEXT_SIZE APP_X APP_Y APPLICATIONS_X APPLICATIONS_Y BG_TOP \
    BG_BOTTOM SPOT_COLOR ARROW_STYLE ARROW_COLOR ARROW_WIDTH ARROW_BEND ARROW_GAP HINT_COLOR HINT_SIZE HINT_BOTTOM; do
    export "DMG_$name=${!name-}"
  done
  DMG_HINT_TEXT="$(fill "${HINT_TEXT-}")" DMG_APP_NAME="$APP_NAME" DMG_APP_PATH="$APP_PATH" \
    swift "$HERE/tools/background.swift" "$1"
}

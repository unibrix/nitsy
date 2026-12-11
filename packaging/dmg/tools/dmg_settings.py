# dmgbuild settings. make-dmg.sh passes every value with -D (they arrive in `defines`); edit dmg.conf, not this file.
# Reference: https://dmgbuild.readthedocs.io/en/latest/
import os.path

app = defines["app"]
app_name = os.path.basename(app)

format = defines["format"]
filesystem = defines["filesystem"]

files = [app]
symlinks = {"Applications": "/Applications"}
# No hide_extensions: it writes Finder information onto the app bundle, which a strict signature check rejects
# ("resource fork, Finder information, or similar detritus not allowed"). Finder hides ".app" by default anyway.

if defines.get("icon"):
    icon = defines["icon"]

# dmgbuild picks up NAME@2x.png next to the background and merges both into one Retina TIFF.
background = defines["background"]

window_rect = (
    (int(defines["window_x"]), int(defines["window_y"])),
    (int(defines["width"]), int(defines["height"])),
)
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
arrange_by = None
label_pos = "bottom"
icon_size = float(defines["icon_size"])
text_size = float(defines["text_size"])

icon_locations = {
    app_name: (int(defines["app_x"]), int(defines["app_y"])),
    "Applications": (int(defines["applications_x"]), int(defines["applications_y"])),
}

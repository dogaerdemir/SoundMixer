import os

app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")
icon_locations = {"Sound Mixer.app": (132, 112), "Applications": (388, 112)}
window_rect = ((240, 240), (520, 252))
icon_size = 108
text_size = 13
format = "UDZO"
show_status_bar = False
show_pathbar = False
show_sidebar = False
show_toolbar = False
include_icon_view_settings = "always"
include_list_view_settings = "never"

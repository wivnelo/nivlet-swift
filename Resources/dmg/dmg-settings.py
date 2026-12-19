import os.path

application = defines['app']  # noqa: F821
appname = os.path.basename(application)

format = 'ULFO'
filesystem = 'HFS+'
files = [application]
symlinks = {'Applications': '/Applications'}
background = defines['background']  # noqa: F821
window_rect = ((200, 120), (660, 400))
default_view = 'icon-view'
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False
arrange_by = None
icon_size = 128
text_size = 13
label_pos = 'bottom'
icon_locations = {appname: (180, 190), 'Applications': (480, 190)}

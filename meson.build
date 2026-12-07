project('xdg-desktop-portal-singularity', ['vala', 'c'],
  version: '0.1.0',
  meson_version: '>= 0.59.0',
)

i18n = import('i18n')
add_project_arguments('-DGETTEXT_PACKAGE="xdg-desktop-portal-singularity"', language: 'c')
add_project_arguments('-D_GNU_SOURCE', language: 'c')
subdir('po')

gnome = import('gnome')
cc = meson.get_compiler('c')
valac = meson.get_compiler('vala')

# Dependencies
gtk4_dep = dependency('gtk4')
gio_dep = dependency('gio-2.0')
gio_unix_dep = dependency('gio-unix-2.0')
gee_dep = dependency('gee-0.8')
json_dep = dependency('json-glib-1.0')
gtk4_unix_print_dep = dependency('gtk4-unix-print')
gtk4_wayland_dep = dependency('gtk4-wayland')
wayland_client_dep = dependency('wayland-client')
posix_dep = valac.find_library('posix')
xkb_dep = dependency('xkbcommon')
gtk4_layer_shell_dep = dependency('gtk4-layer-shell-0')

# Pipewire dependency handled via pkg-config to avoid valac issues
pipewire_cflags = run_command('pkg-config', '--cflags', 'libpipewire-0.3', check: true).stdout().strip().split()
pipewire_libs   = run_command('pkg-config', '--libs',   'libpipewire-0.3', check: true).stdout().strip().split()

# libsingularity dependency
if meson.is_subproject()
  libsingularity_subproj = subproject('libsingularity')
  libsingularity_dep = libsingularity_subproj.get_variable('libsingularity_dep')
  libsingularity_system_dep = libsingularity_subproj.get_variable('libsingularity_system_dep')
else
  libsingularity_dep = dependency('singularity-1.0')
  libsingularity_system_dep = dependency('singularity-system-1.0')
endif

# Protocols
wayland_scanner = find_program('wayland-scanner')

# ext-foreign-toplevel-list-v1 (needed as dependency for image-capture-source)
tl_proto_xml = 'protocols/ext-foreign-toplevel-list-v1.xml'
tl_proto_c = custom_target(
  'ext-foreign-toplevel-list-v1-protocol.c',
  output: 'ext-foreign-toplevel-list-v1-protocol.c',
  input: tl_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
tl_proto_h = custom_target(
  'ext-foreign-toplevel-list-v1-client-protocol.h',
  output: 'ext-foreign-toplevel-list-v1-client-protocol.h',
  input: tl_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)

# ext-image-capture-source-v1
src_proto_xml = 'protocols/ext-image-capture-source-v1.xml'
src_proto_c = custom_target(
  'ext-image-capture-source-v1-protocol.c',
  output: 'ext-image-capture-source-v1-protocol.c',
  input: src_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
src_proto_h = custom_target(
  'ext-image-capture-source-v1-client-protocol.h',
  output: 'ext-image-capture-source-v1-client-protocol.h',
  input: src_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)

# ext-image-copy-capture-v1
copy_proto_xml = 'protocols/ext-image-copy-capture-v1.xml'
copy_proto_c = custom_target(
  'ext-image-copy-capture-v1-protocol.c',
  output: 'ext-image-copy-capture-v1-protocol.c',
  input: copy_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
copy_proto_h = custom_target(
  'ext-image-copy-capture-v1-client-protocol.h',
  output: 'ext-image-copy-capture-v1-client-protocol.h',
  input: copy_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)

libsingularity_proj = subproject('libsingularity')
sharing_host_dep = libsingularity_proj.get_variable('libsingularity_sharing_host_dep')
sharing_host_vapidir = libsingularity_proj.get_variable('sharing_host_vapidir')

sources = files(
  'src/main.vala',
  'src/settings.vala',
  'src/screenshot.vala',
  'src/screencast.vala',
  'src/screencast_types.vala',
  'src/screencast_backend.c',
  'src/screencast_format.c',
  'src/screen_recorder.vala',
  'src/file_chooser_portal.vala',
  'src/notification.vala',
  'src/inhibit.vala',
  'src/access.vala',
  'src/account.vala',
  'src/email.vala',
  'src/lockdown.vala',
  'src/wallpaper.vala',
  'src/app_chooser.vala',
  'src/open_uri.vala',
  'src/print.vala',
  'src/dynamic_launcher.vala',
  'src/ush.vala',
  'src/portal_request.vala',
  'src/consent.vala',
  'src/shortcut_triggers.vala',
  'src/global_shortcuts.vala',
  'src/background.vala',
  'src/toplevel_monitor.c',
  'src/toplevel_monitor.vapi',
  'src/usb.vala',
  'src/remote_desktop.vala',
  'src/dbus_helper.c',
)

executable('xdg-desktop-portal-singularity',
  sources: sources,
  include_directories: include_directories('src'),
  dependencies: [
    sharing_host_dep,
    gtk4_layer_shell_dep,
    gtk4_dep,
    gio_dep,
    gio_unix_dep,
    gee_dep,
    json_dep,
    gtk4_unix_print_dep,
    gtk4_wayland_dep,
    wayland_client_dep,
    posix_dep,
    libsingularity_dep,
    libsingularity_system_dep,
    cc.find_library('m')
  ],
  c_args: pipewire_cflags,
  link_args: pipewire_libs,
  vala_args: ['--pkg=gtk4-unix-print', '--pkg=gtk4-wayland', '--vapidir=' + meson.current_source_dir() / 'src', '--vapidir=' + sharing_host_vapidir, '--pkg=rd_wayland'],
  install: true,
  install_dir: get_option('libexecdir')
)

# Standalone screencast output chooser. Run as a separate process by the
# portal so GTK is never initialised inside the portal daemon (which would
# deadlock on its own Settings portal query during Gtk.init).
executable('singularity-screencast-chooser',
  sources: files(
    'src/screencast_source_picker.vala',
    'src/screencast_types.vala',
    'src/chooser_main.vala',
  ),
  dependencies: [
    gtk4_dep,
    gio_dep,
    json_dep,
    libsingularity_dep,
  ],
  install: true,
  install_dir: get_option('libexecdir')
)

executable('singularity-portal-consent',
  sources: files(
    'src/consent.vala',
    'src/consent_dialog.vala',
    'src/consent_main.vala',
  ),
  dependencies: [
    gtk4_dep,
    gio_dep,
    gio_unix_dep,
    json_dep,
    gtk4_layer_shell_dep,
    libsingularity_dep,
  ],
  install: true,
  install_dir: get_option('libexecdir')
)

privacy_portals_test = executable(
  'test-privacy-portals',
  sources: files(
    'tests/test_privacy_portals.vala',
    'src/portal_request.vala',
    'src/consent.vala',
    'src/shortcut_triggers.vala',
    'src/global_shortcuts.vala',
    'src/background.vala',
    'src/toplevel_monitor.c',
    'src/toplevel_monitor.vapi',
    'src/usb.vala',
    'src/access.vala',
  ) + [tl_proto_c, tl_proto_h],
  include_directories: include_directories('src'),
  dependencies: [gio_dep, gio_unix_dep, json_dep, wayland_client_dep, gee_dep, libsingularity_system_dep],
)

test(
  'privacy-portals',
  privacy_portals_test,
  suite: 'privacy-unit',
)

screencast_contract_test = executable(
  'test-screencast-contract',
  sources: files(
    'tests/test_screencast_contract.vala',
    'tests/screencast_backend_stub.c',
    'src/screencast.vala',
    'src/screencast_types.vala',
  ),
  include_directories: include_directories('src'),
  dependencies: [gio_dep, json_dep],
)

test(
  'screencast-contract',
  screencast_contract_test,
  suite: 'screencast-unit',
)

screen_recorder_test = executable(
  'test-screen-recorder',
  sources: files(
    'tests/test_screen_recorder.vala',
    'tests/screencast_backend_stub.c',
    'src/screen_recorder.vala',
    'src/screencast.vala',
    'src/screencast_types.vala',
  ),
  include_directories: include_directories('src'),
  dependencies: [gio_dep, json_dep],
)

test(
  'screen-recorder',
  screen_recorder_test,
  suite: 'screencast-unit',
)

screencast_format_test = executable(
  'test-screencast-format',
  sources: files(
    'tests/test_screencast_format.c',
    'src/screencast_format.c',
  ),
  include_directories: include_directories('src'),
  dependencies: [gio_dep, wayland_client_dep],
)

test(
  'screencast-format',
  screencast_format_test,
  suite: 'screencast-unit',
)

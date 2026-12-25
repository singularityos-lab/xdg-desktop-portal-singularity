project('xdg-desktop-portal-singularity', 'c',
  version: '0.1.0',
  meson_version: '>= 0.59.0',
)

i18n = import('i18n')
add_project_arguments('-DGETTEXT_PACKAGE="xdg-desktop-portal-singularity"', language: 'c')
add_project_arguments('-D_GNU_SOURCE', language: 'c')
subdir('po')

cc = meson.get_compiler('c')
foundation_binaries = get_option('foundation_binaries')

if get_option('legacy_vala')
  add_languages('vala', native: false)

  gnome = import('gnome')
  valac = meson.get_compiler('vala')

  # Dependencies
  sit_dep = dependency('sit-1')
  gio_dep = dependency('gio-2.0')
  gio_unix_dep = dependency('gio-unix-2.0')
  gee_dep = dependency('gee-0.8')
  json_dep = dependency('json-glib-1.0')
  sit_unix_print_dep = dependency('sit-1-unix-print')
  sit_wayland_dep = dependency('sit-1-wayland')
  wayland_client_dep = dependency('wayland-client')
  posix_dep = valac.find_library('posix')
  xkb_dep = dependency('xkbcommon')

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
    'legacy/src/main.vala',
    'legacy/src/settings.vala',
    'legacy/src/screenshot.vala',
    'legacy/src/screencast.vala',
    'legacy/src/screencast_types.vala',
    'legacy/src/screencast_backend.c',
    'legacy/src/screencast_format.c',
    'legacy/src/screen_recorder.vala',
    'legacy/src/file_chooser_portal.vala',
    'legacy/src/notification.vala',
    'legacy/src/inhibit.vala',
    'legacy/src/access.vala',
    'legacy/src/account.vala',
    'legacy/src/email.vala',
    'legacy/src/lockdown.vala',
    'legacy/src/wallpaper.vala',
    'legacy/src/app_chooser.vala',
    'legacy/src/open_uri.vala',
    'legacy/src/print.vala',
    'legacy/src/dynamic_launcher.vala',
    'legacy/src/ush.vala',
    'legacy/src/portal_request.vala',
    'legacy/src/consent.vala',
    'legacy/src/shortcut_triggers.vala',
    'legacy/src/global_shortcuts.vala',
    'legacy/src/background.vala',
    'legacy/src/toplevel_monitor.c',
    'legacy/src/toplevel_monitor.vapi',
    'legacy/src/usb.vala',
    'legacy/src/remote_desktop.vala',
    'legacy/src/dbus_helper.c',
  )

  executable('xdg-desktop-portal-singularity',
    sources: sources,
    include_directories: include_directories('legacy/src'),
    dependencies: [
      sharing_host_dep,
      sit_dep,
      gio_dep,
      gio_unix_dep,
      gee_dep,
      json_dep,
      sit_unix_print_dep,
      sit_wayland_dep,
      wayland_client_dep,
      posix_dep,
      libsingularity_dep,
      libsingularity_system_dep,
      cc.find_library('m')
    ],
    c_args: pipewire_cflags,
    link_args: pipewire_libs,
    vala_args: ['--pkg=sit-1-unix-print', '--pkg=sit-1-wayland', '--vapidir=' + meson.current_source_dir() / 'legacy' / 'src', '--vapidir=' + sharing_host_vapidir, '--pkg=rd_wayland'],
    install: true,
    install_dir: get_option('libexecdir')
  )

  # Standalone screencast output chooser. Run as a separate process by the
  # portal so GTK is never initialised inside the portal daemon (which would
  # deadlock on its own Settings portal query during Gtk.init).
  executable('singularity-screencast-chooser',
    sources: files(
      'legacy/src/screencast_source_picker.vala',
      'legacy/src/screencast_types.vala',
      'legacy/src/chooser_main.vala',
    ),
    dependencies: [
      sit_dep,
      gio_dep,
      json_dep,
      libsingularity_dep,
    ],
    install: true,
    install_dir: get_option('libexecdir')
  )

  executable('singularity-portal-consent',
    sources: files(
      'legacy/src/consent.vala',
      'legacy/src/consent_dialog.vala',
      'legacy/src/consent_main.vala',
    ),
    dependencies: [
      sit_dep,
      gio_dep,
      gio_unix_dep,
      json_dep,
      libsingularity_dep,
    ],
    install: true,
    install_dir: get_option('libexecdir')
  )

  privacy_portals_test = executable(
    'test-privacy-portals',
    sources: files(
      'legacy/tests/test_privacy_portals.vala',
      'legacy/src/portal_request.vala',
      'legacy/src/consent.vala',
      'legacy/src/shortcut_triggers.vala',
      'legacy/src/global_shortcuts.vala',
      'legacy/src/background.vala',
      'legacy/src/toplevel_monitor.c',
      'legacy/src/toplevel_monitor.vapi',
      'legacy/src/usb.vala',
      'legacy/src/access.vala',
    ) + [tl_proto_c, tl_proto_h],
    include_directories: include_directories('legacy/src'),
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
      'legacy/tests/test_screencast_contract.vala',
      'legacy/tests/screencast_backend_stub.c',
      'legacy/src/screencast.vala',
      'legacy/src/screencast_types.vala',
    ),
    include_directories: include_directories('legacy/src'),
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
      'legacy/tests/test_screen_recorder.vala',
      'legacy/tests/screencast_backend_stub.c',
      'legacy/src/screen_recorder.vala',
      'legacy/src/screencast.vala',
      'legacy/src/screencast_types.vala',
    ),
    include_directories: include_directories('legacy/src'),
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
      'legacy/tests/test_screencast_format.c',
      'legacy/src/screencast_format.c',
    ),
    include_directories: include_directories('legacy/src'),
    dependencies: [gio_dep, wayland_client_dep],
  )

  test(
    'screencast-format',
    screencast_format_test,
    suite: 'screencast-unit',
  )
elif foundation_binaries == ''
  foundationc = find_program('foundationc')
  foreach program : ['xdg-desktop-portal-singularity', 'singularity-screencast-chooser', 'singularity-portal-consent']
    run_command('foundation', 'package', 'prepare', meson.current_source_dir(), check: true)
    custom_target(program,
      output: program,
      command: [foundationc, 'build', meson.current_source_dir() / program,
                '--backend', 'llvm', '-o', '@OUTPUT@'],
      build_always_stale: true,
      build_by_default: true,
      install: true,
      install_dir: get_option('libexecdir'),
    )
  endforeach
else
  foreach program : ['xdg-desktop-portal-singularity', 'singularity-screencast-chooser', 'singularity-portal-consent']
    install_data(foundation_binaries / program,
      install_mode: 'rwxr-xr-x',
      install_dir: get_option('libexecdir'),
    )
  endforeach
endif

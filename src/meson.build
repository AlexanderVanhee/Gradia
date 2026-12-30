gradia_sources = files(
  'alignment-guides.vala',
  'angle-selector.vala',
  'app-constants.vala',
  'application.vala',
  'aspect-ratio-button.vala',
  'aspect_ratio.vala',
  'background-aspect-ratio-selector.vala',
  'background-selector.vala',
  'background.vala',
  'capture-session.vala',
  'capture-style-controls.vala',
  'capture-window.vala',
  'colors.vala',
  'composition.vala',
  'crop-overlay.vala',
  'dialogs.vala',
  'document.vala',
  'drawing-actions.vala',
  'drawing-overlay.vala',
  'drawing-tools-grid.vala',
  'drawing-tools-group.vala',
  'font-dropdown.vala',
  'geometry.vala',
  'gl/dmabuf.vala',
  'gl/program.vala',
  'gl/renderer.vala',
  'gradient-editor.vala',
  'gradient-step-dialog.vala',
  'gradient-view.vala',
  'history.vala',
  'image-exporters.vala',
  'image-loaders.vala',
  'image-io.vala',
  'image-sidebar.vala',
  'image-stack.vala',
  'line-preview.vala',
  'loaded-image.vala',
  'main.vala',
  'mesh-gradient-dialog.vala',
  'misc.vala',
  'ocr-dialog.vala',
  'ocr.vala',
  'painter.vala',
  'picture-geometry.vala',
  'pin-window.vala',
  'preferences-window.vala',
  'preset-button.vala',
  'provider-pages.vala',
  'qr-scan.vala',
  'quick-color-picker.vala',
  'scene.vala',
  'selection.vala',
  'selectors.vala',
  'settings.vala',
  'source-image-generator.vala',
  'stroke-path.vala',
  'text-editor.vala',
  'text-line.vala',
  'tool-config.vala',
  'tool-layout.vala',
  'transparency-background.vala',
  'welcome-page.vala',
  'window.vala',
  'zoom-controller.vala',
)

blueprints = custom_target('blueprints',
  input: files(
    'background_selector.blp',
    'confirm_close_dialog.blp',
    'custom_provider_page.blp',
    'drawing_tools_group.blp',
    'gradient_selector.blp',
    'gradient_step_dialog.blp',
    'image_generator_window.blp',
    'image_selector.blp',
    'image_sidebar.blp',
    'image_stack.blp',
    'main_window.blp',
    'ocr_dialog.blp',
    'ocr_model_page.blp',
    'preferences_window.blp',
    'provider_detail_page.blp',
    'provider_list_page.blp',
    'recent_picker.blp',
    'shortcuts-dialog.blp',
    'solid_selector.blp',
    'welcome_page.blp',
  ),
  output: '.',
  command: [
    find_program('blueprint-compiler'),
    'batch-compile',
    '@OUTPUT@',
    '@CURRENT_SOURCE_DIR@',
    '@INPUT@',
  ],
)

gradia_src_resources = gnome.compile_resources('gradia-src-resources',
  'gradia.gresource.xml',
  c_name: 'gradia_src',
  source_dir: meson.current_build_dir(),
  dependencies: blueprints,
)

settings_vala = custom_target('settings-vala',
  input: meson.project_source_root() / 'data' / '@0@.gschema.xml'.format(PROJECT_RDNN_NAME),
  output: 'settings-generated.vala',
  command: [find_program('python3'), files('../build-aux/gen-settings.py'), '@INPUT@', '@OUTPUT@'],
)

config_vala = configure_file(
  input: 'config.vala.in',
  output: 'config.vala',
  configuration: conf,
)

gradia_deps = [
  dependency('glib-2.0', version: '>= 2.80'),
  dependency('gio-unix-2.0'),
  dependency('gtk4', version: '>= 4.18'),
  dependency('libadwaita-1', version: '>= 1.8'),
  dependency('gtksourceview-5'),
  dependency('libsoup-3.0'),
  dependency('json-glib-1.0'),
  dependency('gee-0.8'),
  dependency('libportal'),
  dependency('libportal-gtk4'),
  dependency('pangocairo'),
  dependency('glycin-2'),
  dependency('glycin-gtk4-2'),
  meson.get_compiler('c').find_library('m', required: false),
]

add_project_arguments(
  '-DGETTEXT_PACKAGE="gradia"',
  '-w',
  language: 'c',
)

gradia_deps += [
  dependency('epoxy'),
  dependency('gbm'),
  declare_dependency(include_directories: include_directories('gl'), link_with: static_library('gd-vk',
    'gl/vk-modifiers.c', dependencies: [dependency('glib-2.0'), dependency('vulkan')])),
]
foreach vapi : ['epoxy', 'epoxy-egl', 'gbm', 'gd-vk', 'malloc']
  gradia_deps += meson.get_compiler('vala').find_library(vapi, dirs: meson.current_source_dir() / 'vapi')
endforeach

zxing_args = []
zxing = dependency('zxing', version: '>= 3.0', required: get_option('qr'))
if zxing.found()
  gradia_deps += [zxing, meson.get_compiler('vala').find_library('zxing', dirs: meson.current_source_dir() / 'vapi')]
  zxing_args = ['--define=HAVE_ZXING']
endif

executable('gradia',
  gradia_sources + [config_vala, settings_vala, gradia_resources, gradia_src_resources,
   gnome.compile_resources('shaders-resources', 'shaders.gresource.xml')],
  dependencies: gradia_deps,
  vala_args: zxing_args + [
    '--gresources=' + meson.project_source_root() / 'data' / 'gradia.gresource.xml.in',
    '--gresources=' + meson.current_source_dir() / 'gradia.gresource.xml',
    '--gresourcesdir=' + meson.project_build_root() / 'data',
    '--gresourcesdir=' + meson.current_build_dir(),
    '--target-glib=2.80',
    '--pkg=posix',
    '--vapidir=' + meson.current_source_dir() / 'vapi',
  ],
  install: true,
)

executable('gradia-daemon', 'gradia-daemon.c',
  dependencies: dependency('libsystemd'),
  c_args: [
    '-DAPP_ID="@0@"'.format(APPLICATION_ID),
    '-DBINDIR="@0@"'.format(get_option('prefix') / get_option('bindir')),
    '-DLOCALE_DIR="@0@"'.format(get_option('prefix') / get_option('localedir')),
  ],
  install: true,
)

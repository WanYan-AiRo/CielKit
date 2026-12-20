#!/bin/sh
# Run in Godot source at 4.7.2-stable after applying the included patch.
set -eu
exec scons -j7 platform=linuxbsd target=template_debug arch=x86_64 \
  optimize=none debug_symbols=no disable_3d=yes disable_advanced_gui=yes \
  x11=yes opengl3=yes vulkan=no wayland=no \
  alsa=no pulseaudio=no dbus=no speechd=no fontconfig=yes udev=no accesskit=no \
  modules_enabled_by_default=no module_gdscript_enabled=yes \
  module_text_server_fb_enabled=yes module_freetype_enabled=yes \
  module_godot_physics_2d_enabled=yes module_webp_enabled=yes module_svg_enabled=yes \
  scu_build=yes scu_limit=6

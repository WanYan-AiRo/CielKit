#!/bin/sh
set -eu
root=$(pwd)
cd godot
export PATH="$root/cross/bin:$PATH"
export PYTHONPATH="$root/scons-local"
exec python3 -m SCons -j8 platform=windows arch=x86_64 target=template_debug mingw_prefix="$root/cross" use_llvm=yes windows_subsystem=console optimize=none debug_symbols=no disable_3d=yes disable_advanced_gui=yes opengl3=yes vulkan=no d3d12=no angle=no accesskit=no modules_enabled_by_default=no module_gdscript_enabled=yes module_text_server_fb_enabled=yes module_freetype_enabled=yes module_godot_physics_2d_enabled=yes module_webp_enabled=yes module_svg_enabled=yes scu_build=yes scu_limit=6

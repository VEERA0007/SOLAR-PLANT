#!/usr/bin/env bash
# Puts the login-page emblem on the app icon of each platform.
# Run after tools/scaffold.sh and `flutter pub get`.   Usage: tools/make-icons.sh android,ios,web,windows,macos
# (Linux gets its icon from tools/scaffold.sh.)
set -euo pipefail
PLATFORMS="${1:-android}"
CFG=flutter_launcher_icons.yaml

{
  echo "flutter_launcher_icons:"
  echo "  image_path: \"assets/icon/app_icon.png\""
  if [[ "$PLATFORMS" == *android* ]]; then
    echo "  android: \"ic_launcher\""
    echo "  min_sdk_android: 24"
    echo "  adaptive_icon_background: \"#1D8CF8\""
    echo "  adaptive_icon_foreground: \"assets/icon/app_icon_adaptive.png\""
  fi
  if [[ "$PLATFORMS" == *ios* ]]; then
    echo "  ios: true"
    echo "  image_path_ios: \"assets/icon/app_icon_full.png\""
    echo "  remove_alpha_ios: true"
  fi
  if [[ "$PLATFORMS" == *web* ]]; then
    echo "  web:"
    echo "    generate: true"
    echo "    image_path: \"assets/icon/app_icon.png\""
    echo "    background_color: \"#FFFFFF\""
    echo "    theme_color: \"#1D8CF8\""
  fi
  if [[ "$PLATFORMS" == *windows* ]]; then
    echo "  windows:"
    echo "    generate: true"
    echo "    image_path: \"assets/icon/app_icon.png\""
    echo "    icon_size: 256"
  fi
  if [[ "$PLATFORMS" == *macos* ]]; then
    echo "  macos:"
    echo "    generate: true"
    echo "    image_path: \"assets/icon/app_icon.png\""
  fi
} > "$CFG"

cat "$CFG"
dart run flutter_launcher_icons -f "$CFG"

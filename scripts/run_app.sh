#!/usr/bin/env bash
# Launches Flutter on a selected device, or starts an AVD with --emulator.

set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"

local_properties=android/local.properties
if [[ -c /dev/nvidiactl ]]; then
  export __NV_PRIME_RENDER_OFFLOAD=1
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  export __VK_LAYER_NV_optimus=NVIDIA_only
fi

if [[ "${1:-}" == "--emulator" ]]; then
  if [[ -z "${2:-}" || "$2" == -* ]]; then
    echo "Usage: $0 --emulator AVD [emulator options]" >&2
    exit 2
  fi
  avd="$2"
  shift 2
  android_sdk=''
  if [[ -r "$local_properties" ]]; then
    android_sdk="$(sed -n 's/^sdk\.dir=//p' "$local_properties")"
  fi
  android_sdk="${android_sdk:-${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}}"
  emulator=emulator
  if [[ -n "$android_sdk" && -x "$android_sdk/emulator/emulator" ]]; then
    emulator="$android_sdk/emulator/emulator"
  fi
  if ! command -v "$emulator" >/dev/null 2>&1; then
    echo "Android Emulator was not found. Check sdk.dir in $local_properties." >&2
    exit 1
  fi
  exec "$emulator" -avd "$avd" -gpu host "$@"
fi

flutter=flutter
if [[ -r "$local_properties" ]]; then
  flutter_sdk="$(sed -n 's/^flutter\.sdk=//p' "$local_properties")"
  if [[ -n "$flutter_sdk" && -x "$flutter_sdk/bin/flutter" ]]; then
    flutter="$flutter_sdk/bin/flutter"
  fi
fi
if ! command -v "$flutter" >/dev/null 2>&1; then
  echo "Flutter was not found. Run scripts/setup_flutter_android_ubuntu.sh first,"
  echo "then open a new terminal."
  exit 1
fi

server_host="${SERVER_HOST:-}"
if [[ "${1:-}" == "--server-host" ]]; then
  if [[ -z "${2:-}" ]]; then
    echo "Usage: $0 [--server-host HOST] [additional flutter run options]"
    exit 1
  fi
  server_host="$2"
  shift 2
fi

echo "Fetching Flutter packages..."
"$flutter" pub get

echo "Available devices:"
"$flutter" devices

if [[ -n "$server_host" ]]; then
  echo "Launching with backend host: $server_host"
  exec "$flutter" run --dart-define="SERVER_HOST=$server_host" "$@"
fi

exec "$flutter" run "$@"

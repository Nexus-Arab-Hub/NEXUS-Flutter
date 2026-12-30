#!/usr/bin/env bash
# Installs the local Flutter SDK and the tools required to develop this project
# on Ubuntu. It does not create an emulator or start the app.

set -euo pipefail

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "This setup script is intended for Ubuntu/Linux."
  exit 1
fi

case "$(uname -m)" in
  x86_64) flutter_arch="x64" ;;
  aarch64|arm64) flutter_arch="arm64" ;;
  *)
    echo "Unsupported processor architecture: $(uname -m)"
    exit 1
    ;;
esac

echo "Installing required Linux packages..."
sudo apt update
sudo apt install -y curl git unzip xz-utils zip libglu1-mesa python3

if ! command -v flutter >/dev/null 2>&1; then
  flutter_root="$HOME/develop/flutter"
  mkdir -p "$HOME/develop"

  echo "Downloading the current stable Flutter SDK..."
  flutter_url="$(python3 - "$flutter_arch" <<'PY'
import json
import sys
from urllib.request import urlopen

architecture = sys.argv[1]
with urlopen('https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json') as response:
    releases = json.load(response)
release = next(item for item in releases['releases'] if item['hash'] == releases['current_release']['stable'])
archive = release['archive']
if architecture == 'arm64':
    archive = archive.replace('flutter_linux_', 'flutter_linux_arm64_')
print('https://storage.googleapis.com/flutter_infra_release/releases/' + archive)
PY
  )"

  temp_archive="$(mktemp --suffix=.tar.xz)"
  trap 'rm -f "$temp_archive"' EXIT
  curl --fail --location "$flutter_url" --output "$temp_archive"
  tar -xf "$temp_archive" -C "$HOME/develop"

  if [[ ! -x "$flutter_root/bin/flutter" ]]; then
    echo "Flutter extraction did not produce $flutter_root/bin/flutter."
    exit 1
  fi

  path_line='export PATH="$PATH:$HOME/develop/flutter/bin"'
  if ! grep -Fqx "$path_line" "$HOME/.bashrc" 2>/dev/null; then
    printf '\n# Flutter SDK\n%s\n' "$path_line" >> "$HOME/.bashrc"
  fi
  export PATH="$PATH:$flutter_root/bin"
else
  echo "Flutter is already installed: $(command -v flutter)"
fi

if ! command -v android-studio >/dev/null 2>&1; then
  echo "Installing Android Studio..."
  sudo snap install android-studio --classic
else
  echo "Android Studio is already installed."
fi

echo
echo "Setup complete. Next, open Android Studio and install the Android SDK and"
echo "create an emulator in More Actions > SDK Manager / Device Manager."
echo "Then reopen your terminal and run: flutter doctor"
echo "Accept Android licenses with: flutter doctor --android-licenses"

#!/usr/bin/env bash
set -uo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." || exit 1
project=$PWD
state="$project/.dart_tool/nexus-android-build"

active_build() {
  local process working_directory
  while read -r process; do
    working_directory=$(readlink "/proc/$process/cwd" 2>/dev/null) || continue
    if [[ "$working_directory" == "$project" || "$working_directory" == "$project/android" ]]; then
      return 0
    fi
  done < <(pgrep -u "$UID" -f '[f]lutter_tools.snapshot (build|run)|[G]radleWrapperMain.*assemble' || :)
  return 1
}

status() {
  local run='' result='' apk='app-profile.apk'
  if [[ -e "$state/latest" ]]; then
    IFS= read -r run < "$state/latest"
  fi
  if [[ -n "$run" && -f "$run/exit" ]]; then
    IFS= read -r result < "$run/exit"
  fi
  if [[ -n "$run" && -f "$run/apk-name" ]]; then
    IFS= read -r apk < "$run/apk-name"
  fi

  if [[ -e "$state/lock" ]] && ! flock -sn "$state/lock" true; then
    if [[ -z "$result" ]]; then
      printf 'running | log=%s | APK=%s\n' "${run:+$run/build.log}" "${run:+$run/$apk}"
    else
      printf 'running | log=pending | APK=pending\n'
    fi
  elif active_build; then
    printf 'running | log=external terminal | APK=pending\n'
  elif [[ -z "$run" ]]; then
    printf 'no build recorded\n'
  elif [[ "$result" == 0 && -s "$run/$apk" ]]; then
    printf 'succeeded | exit=0 | log=%s/build.log | APK=%s/%s\n' "$run" "$run" "$apk"
  else
    printf 'failed | exit=%s | log=%s/build.log | APK=none\n' "${result:-unknown (interrupted)}" "$run"
  fi
}

usage() {
  printf 'Usage: %s {build [profile|release]|status}\n' "$0" >&2
  exit 2
}

case "${1:-}" in
  status) status; exit 0 ;;
  build) ;;
  *) usage ;;
esac
mode=${2:-profile}
if [[ $# -gt 2 || ( "$mode" != profile && "$mode" != release ) ]]; then
  usage
fi
apk="app-$mode.apk"
output="$project/build/app/outputs/flutter-apk/$apk"

mkdir -p -- "$state" || exit 1
exec 9>"$state/lock"
if ! flock -xn 9 || active_build; then
  status
  exit 75
fi

run=$(mktemp -d "$state/run.XXXXXXXX") || exit 1
printf '%s\n' "$apk" > "$run/apk-name" || exit 1
printf '%s\n' "$run" > "$state/latest.tmp" || exit 1
mv -- "$state/latest.tmp" "$state/latest" || exit 1
touch "$run/build.log" || exit 1

finish() {
  local result=$?
  trap - EXIT HUP INT TERM
  if [[ "$result" == 0 ]]; then
    printf 'Android build succeeded | exit=0 | log=%s/build.log | APK=%s/%s\n' "$run" "$run" "$apk"
  else
    if [[ -f "$run/previous.apk" ]]; then
      mv -n -- "$run/previous.apk" "$output"
    fi
    printf 'Android build failed | exit=%s | log=%s/build.log | APK=none\n' "$result" "$run"
  fi | tee -a "$run/build.log"
  printf '%s\n' "$result" > "$run/exit.tmp" &&
    mv -- "$run/exit.tmp" "$run/exit"
  exit "$result"
}
trap finish EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

sdk=$(sed -n 's/^flutter\.sdk=//p' android/local.properties 2>/dev/null | head -n 1)
if [[ -z "$sdk" || ! -x "$sdk/bin/flutter" ]]; then
  printf 'Set flutter.sdk to the project Flutter SDK in android/local.properties.\n' | tee -a "$run/build.log" >&2
  exit 1
fi

# Keep the previous APK and Gradle intermediates while requiring this run to
# produce the final Flutter output, even if compilation is fully incremental.
if [[ -e "$output" ]]; then
  mv -- "$output" "$run/previous.apk" || exit 1
fi
flutter_args=(build apk "--$mode" --no-pub)
if [[ "$mode" == profile ]]; then
  flutter_args+=(--target-platform android-arm64)
fi
if [[ -n "${SERVER_HOST:-}" ]]; then
  flutter_args+=("--dart-define=SERVER_HOST=$SERVER_HOST")
fi
if [[ "${NEXUS_DEFER_OTP_FOCUS:-}" == true ]]; then
  flutter_args+=(--dart-define=NEXUS_DEFER_OTP_FOCUS=true)
fi
"$sdk/bin/flutter" "${flutter_args[@]}" 2>&1 | tee -a "$run/build.log"
result=$?
if [[ "$result" != 0 || ! -s "$output" ]]; then
  if [[ "$result" == 0 ]]; then
    printf 'Flutter exited successfully without a fresh APK.\n' | tee -a "$run/build.log"
    result=1
  fi
  exit "$result"
fi
cp -- "$output" "$run/$apk" || exit 1
exit 0

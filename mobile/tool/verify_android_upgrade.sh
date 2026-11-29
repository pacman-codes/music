#!/usr/bin/env bash
# Run only against the GitHub Actions disposable emulator, never a user's phone.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]]
mapfile -t serials < <(adb devices | awk '$2=="device" {print $1}')
[[ "${#serials[@]}" == 1 && "${serials[0]}" == emulator-* ]]
export ANDROID_SERIAL="${serials[0]}"
dir="$RUNNER_TEMP/lain-upgrade"
pkg=ink.soodoo.lain
adb install "$dir/old.apk"
adb shell "run-as $pkg sh -c 'mkdir -p files && echo lain-upgrade-marker > files/lain-upgrade-smoke'"
[[ "$(adb shell run-as "$pkg" cat files/lain-upgrade-smoke | tr -d '\r\n')" == lain-upgrade-marker ]]
adb install -r "$dir/new.apk"
[[ "$(adb shell run-as "$pkg" cat files/lain-upgrade-smoke | tr -d '\r\n')" == lain-upgrade-marker ]]
package_info="$(adb shell dumpsys package "$pkg")"
grep -q 'versionCode=1002' <<< "$package_info"
if output="$(adb install -r "$dir/wrong.apk" 2>&1)"; then
  echo 'Unexpected acceptance of a differently signed APK'
  exit 1
fi
printf '%s\n' "$output" | grep -q 'INSTALL_FAILED_UPDATE_INCOMPATIBLE'
[[ "$(adb shell run-as "$pkg" cat files/lain-upgrade-smoke | tr -d '\r\n')" == lain-upgrade-marker ]]
echo "SIGNED_UPGRADE_DATA_PRESERVED"

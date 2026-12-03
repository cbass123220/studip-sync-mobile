#!/usr/bin/env bash
set -eu
adb shell cmd connectivity airplane-mode enable
trap 'adb shell cmd connectivity airplane-mode disable >/dev/null' EXIT
test "$(adb shell settings get global airplane_mode_on | tr -d '\r')" = 1
flutter test integration_test/offline_test.dart -d emulator-5554

#!/usr/bin/env bash
# Test the core package and build the app for the iOS Simulator (nothing is uploaded).
#
# All build output (SwiftPM's scratch path and Xcode's derived data) goes to .build/ in
# this folder, which git ignores, so each checkout or worktree has its own. Set
# TM_IOS_CACHE to build somewhere else.
#
# Usage: ios/scripts/build.sh [test|app|all]   (default: all)
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
CACHE="${TM_IOS_CACHE:-$ROOT/.build}"
mkdir -p "$CACHE"

what="${1:-all}"

if [ "$what" = test ] || [ "$what" = all ]; then
  echo "== swift test (core)"
  swift test --package-path Core --scratch-path "$CACHE/core-build"
fi

if [ "$what" = app ] || [ "$what" = all ]; then
  echo "== xcodebuild (app, iOS Simulator)"
  # Unsigned builds carry no entitlements, so the App Group container (and with it the
  # widgets' data) does not exist. TM_SIM_ENTITLEMENTS=1 embeds each target's
  # entitlements file (TM_SIM_ENTITLEMENTS_FILE, set on the app and widget targets only)
  # in the binary's __entitlements section, which the Simulator reads without a
  # signature. Simulator only; device builds need real signing.
  extra=()
  if [ "${TM_SIM_ENTITLEMENTS:-0}" = 1 ]; then
    extra+=('LD_ENTITLEMENTS_SECTION=$(TM_SIM_ENTITLEMENTS_FILE)')
  fi
  xcodebuild \
    -project TokenMonitor.xcodeproj \
    -scheme TokenMonitor \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$CACHE/DerivedData" \
    -clonedSourcePackagesDirPath "$CACHE/SourcePackages" \
    CODE_SIGNING_ALLOWED=NO \
    ${extra[@]+"${extra[@]}"} \
    build -quiet
  echo "App built: $CACHE/DerivedData/Build/Products/Debug-iphonesimulator/TokenMonitor.app"
fi

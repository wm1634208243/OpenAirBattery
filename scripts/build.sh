#!/bin/bash
# Builds the Release app into build/DerivedData/Build/Products/Release/OpenAirBattery.app.
#
# Signing:
#   CODE_SIGN_IDENTITY unset  -> ad-hoc signature ("-"), also used for public CI builds
#   CODE_SIGN_IDENTITY="<name of a code signing certificate in your keychain>" -> stable local identity
# An Apple Development / Developer ID certificate requires the matching DEVELOPMENT_TEAM.
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="${CODE_SIGN_IDENTITY:--}"
# Xcode 27 no longer accepts the macOS 11 deployment target set in the project file.
TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"

xcodebuild -project AirBattery.xcodeproj -scheme AirBattery -configuration Release \
  -derivedDataPath build/DerivedData -skipPackageUpdates -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" MACOSX_DEPLOYMENT_TARGET="$TARGET" \
  ONLY_ACTIVE_ARCH=NO ARCHS="arm64 x86_64" build

echo "Built: $(pwd)/build/DerivedData/Build/Products/Release/OpenAirBattery.app"

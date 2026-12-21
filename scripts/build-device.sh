#!/bin/sh
# Builds the app for an iPhone or iPad with the build number set (see
# build-number.sh). Give the folder for build products as the argument:
#   sh scripts/build-device.sh /tmp/news-rewrite-build
# The app is left in <folder>/Build/Products/Debug-iphoneos/NewsRewrite.app.
# A build made from Xcode itself keeps build number 1.
set -e
cd "$(dirname "$0")/.."
exec xcodebuild -project NewsRewrite.xcodeproj -scheme NewsRewrite -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "${1:?give a folder for build products}" \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$(sh scripts/build-number.sh)" build

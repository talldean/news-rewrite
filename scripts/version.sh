#!/bin/sh
# Prints the full version, for example 0.1.25: the app's version from the
# Xcode project, then the build number (see build-number.sh).
cd "$(dirname "$0")/.."
base=$(sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' NewsRewrite.xcodeproj/project.pbxproj | head -1)
echo "${base:-0}.$(sh scripts/build-number.sh)"

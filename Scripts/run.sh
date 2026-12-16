#!/bin/zsh
# Builds SortHub at full speed (Release) and opens it.
set -e
cd "${0:A:h}/.."
xcodebuild -project SortHub.xcodeproj -scheme SortHub -configuration Release -derivedDataPath build -quiet build
open build/Build/Products/Release/SortHub.app

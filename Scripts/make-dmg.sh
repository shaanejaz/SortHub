#!/bin/zsh
# Packs a built SortHub.app into a disk image whose window explains how to
# install it, including what to do when macOS stops it the first time.
# Usage: make-dmg.sh <SortHub.app> <SortHub.dmg>
set -e
app=${1:A} dmg=${2:A}
cd "${0:A:h}/.."
mkdir -p build
work=$(mktemp -d)
volume=$work/mount
swiftc -swift-version 6 -target "$(uname -m)-apple-macos14" -o build/install-guide Scripts/InstallGuide/main.swift
build/install-guide SortHub/Assets.xcassets/AppIcon.appiconset/icon-256.png $work
tiffutil -cathidpicheck $work/background.png $work/background@2x.png -out $work/background.tiff >/dev/null 2>&1

hdiutil create -quiet -size 60m -fs HFS+ -volname SortHub -layout SPUD $work/draft.dmg
mkdir $volume
hdiutil attach -quiet -nobrowse -noverify -noautoopen -mountpoint $volume $work/draft.dmg
trap 'hdiutil detach -quiet $volume 2>/dev/null || true' EXIT
ditto $app $volume/SortHub.app
ln -s /Applications $volume/Applications
mkdir $volume/.background
cp $work/background.tiff $volume/.background/
python3 Scripts/dmg-layout.py $volume 920 640 96 SortHub.app=330,120 Applications=590,120
rm -rf $volume/.fseventsd $volume/.Trashes
sync
hdiutil detach -quiet $volume
trap - EXIT
rm -f $dmg
hdiutil convert -quiet $work/draft.dmg -format UDZO -imagekey zlib-level=9 -o $dmg
cp $work/install.png build/install.png

#!/bin/zsh
# Redraws the app icon from the app's own artwork.
set -e
cd "${0:A:h}/.."
mkdir -p build
swiftc -swift-version 6 -target "$(uname -m)-apple-macos14" -o build/make-icon \
  SortHub/Models/{FileCategory,ArrangeRule,MovePlan,ScanModels}.swift SortHub/Services/PathGuard.swift \
  SortHub/Models/FileItem.swift SortHub/Views/Components/{Theme,Paper,PaperArt,GlassFolder}.swift Scripts/IconMaker/main.swift
build/make-icon SortHub/Assets.xcassets/AppIcon.appiconset
python3 - SortHub/Assets.xcassets/AppIcon.appiconset/Contents.json <<'PY'
import json, sys
images = [{"idiom": "mac", "scale": f"{s}x", "size": f"{n}x{n}", "filename": f"icon-{n * s}.png"} for n in (16, 32, 128, 256, 512) for s in (1, 2)]
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(sys.argv[1], "w"), indent=1)
PY
# The logo shown inside the app.
cp SortHub/Assets.xcassets/AppIcon.appiconset/icon-128.png SortHub/Assets.xcassets/Logo.imageset/logo.png
cp SortHub/Assets.xcassets/AppIcon.appiconset/icon-256.png SortHub/Assets.xcassets/Logo.imageset/logo@2x.png

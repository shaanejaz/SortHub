#!/bin/zsh
# Creates a messy folder of dummy files for trying SortHub safely.
#   ./Scripts/make-sample-folder.sh         about 60 files of every kind
#   ./Scripts/make-sample-folder.sh 100000  also makes a large folder for speed checks
# Only ever writes inside SampleData/ in this project.
set -e
root="${0:A:h}/../SampleData"
root="${root:A}"
messy="$root/Messy Folder"
rm -rf "$messy"
mkdir -p "$messy"/{Old\ Stuff/Deeper,Trip,website/src,Tool.app/Contents}
cd "$messy"

make() { head -c "$2" /dev/zero > "$1"; touch -t "$3" "$1" }

make "IMG_0001.jpg" 240000 202301151200;  make "IMG_0002.heic" 180000 202303021200
make "Trip/IMG_0001.jpg" 250000 202407041200; make "Trip/beach.png" 900000 202407051200
make "Screenshot 2025-02-01.png" 310000 202502011200; make "logo.svg" 4000 202411101200
make "holiday.mov" 4000000 202407061200;  make "Trip/sunset.mp4" 6000000 202407061900
make "song.mp3" 3500000 202209091200;     make "voice memo.m4a" 800000 202506011200
make "letter.docx" 24000 202401101200;    make "notes.txt" 1200 202501101200
make "Old Stuff/notes.txt" 900 202101101200; make "Old Stuff/Deeper/notes.txt" 700 201901101200
make "README" 300 202001011200;           make "todo.md" 500 202508011200
make "invoice.pdf" 90000 202504011200;    make "Old Stuff/invoice.pdf" 88000 202204011200
make "budget.xlsx" 32000 202501311200;    make "contacts.csv" 5000 202312121200
make "pitch.key" 700000 202410011200;     make "deck.pptx" 1500000 202405051200
make "photos.zip" 2500000 202408081200;   make "backup.tar.gz" 1900000 202306061200
make "script.py" 2200 202503031200;       make "config.json" 800 202503041200
make "Editor.dmg" 5000000 202509011200;   make "Setup.pkg" 2000000 202509021200
make "Inter.ttf" 300000 202202021200;     make "mystery.qqq" 1000 202203031200
for i in {1..30}; do make "Old Stuff/scan $i.jpg" $((i * 3000)) 2022$(printf %02d $((i % 12 + 1)))101200; done

# Sparse files: they report a big size but take no disk space.
mkfile -n 300m "lecture.mkv"; mkfile -n 2g "drone footage.mov"

# Things SortHub should leave alone.
echo '{}' > website/package.json; echo '//' > website/src/index.js
echo x > Tool.app/Contents/Info.plist; echo x > .hidden; echo x > film.mp4.crdownload
ln -s notes.txt "link to notes"
echo "Created $messy"

count="${1:-0}"
if (( count > 0 )); then
  big="$root/Big Folder"
  rm -rf "$big"; mkdir -p "$big"
  python3 - "$big" "$count" <<'PY'
import os, sys
root, count = sys.argv[1], int(sys.argv[2])
exts = "jpg png mov mp3 txt pdf xlsx key zip swift dmg ttf xyz".split()
for i in range(count):
    folder = f"{root}/Group {i // 1000}"
    if i % 1000 == 0: os.makedirs(folder, exist_ok=True)
    path = f"{folder}/file {i}.{exts[i % len(exts)]}"
    with open(path, "wb") as f: f.truncate((i * 7919) % 3_000_000)
    stamp = 1_500_000_000 + (i * 86_400 * 7) % 260_000_000
    os.utime(path, (stamp, stamp))
PY
  echo "Created $big with $count files"
fi

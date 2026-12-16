#!/bin/zsh
# Remakes the pictures in docs/ from the app itself, sorting 100,000 dummy files.
# Takes about five minutes. Needs ffmpeg and webp: brew install ffmpeg webp
set -e
cd "${0:A:h}/.."
TEST_RUNNER_README_PICTURES=1 xcodebuild test -project SortHub.xcodeproj -scheme SortHub -derivedDataPath build -quiet \
  -only-testing:SortHubTests/WindowTests/ReadmePictures
shots=~/Library/Containers/app.sorthub.SortHub/Data/tmp/ReadmePictures
work=$(mktemp -d)
frames=$(ls $shots/storm-*.jpg | wc -l)
ffmpeg=(ffmpeg -y -loglevel error)
round="format=gray,geq=lum='255*lte(hypot(max(max(R-X,X-(W-1-R)),0),max(max(R-Y,Y-(H-1-R)),0)),R)'"

# Film: the preview, the storm, then the result.
fit="scale=960:634:flags=lanczos,settb=AVTB,format=yuv420p"
$ffmpeg -loop 1 -framerate 25 -t 1.3 -i $shots/review.jpg -framerate 25 -start_number 8 -i $shots/storm-%03d.jpg -loop 1 -framerate 25 -t 1.8 -i $shots/done.jpg \
  -f lavfi -i color=white:s=960x634 -filter_complex "[0]${fit}[a];[1]${fit}[b];[2]${fit}[c];[a][b]xfade=duration=0.3:offset=1[ab];
  [ab][c]xfade=duration=0.3:offset=$(( 0.7 + (frames - 8) / 25.0 )),fps=20,format=rgba[v];[3]trim=end_frame=1,${round//R/14}[m];[v][m]alphamerge" $work/%03d.png
# Every frame is a full one. Otherwise traces of earlier frames build up.
img2webp -loop 0 -kmin 0 -kmax 1 -lossy -q 62 -d 50 $work/*.png -o docs/sorting.webp

for name in review files; do
  $ffmpeg -i $shots/$name.jpg -f lavfi -i color=white:s=1600x1057 -filter_complex \
    "[0]scale=1600:1057:flags=lanczos,format=rgba[v];[1]trim=end_frame=1,${round//R/23}[m];[v][m]alphamerge" -frames:v 1 $work/$name.png
  cwebp -quiet -q 88 $work/$name.png -o docs/$name.webp
done

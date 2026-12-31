set -euo pipefail
variant=${1:-Daybreak}
mkdir -p build
python3 scripts/tones.py
# iOS plays alert sounds only from plain files.
for f in Recordings/*.flac; do afconvert -f WAVE -d LEI16@44100 -c 1 "$f" "App/Audio/$(basename "$f" .flac).wav"; done
if [[ $variant == DaybreakWidgets ]]; then xcodegen generate --spec widgets.yml; else xcodegen generate; fi
build_app() {
  xcodebuild -project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination "$1" CODE_SIGNING_ALLOWED=NO build
}
build_app 'generic/platform=iOS Simulator'
build_app 'generic/platform=iOS'
cd build
mkdir -p Payload
ditto dd/Build/Products/Release-iphoneos/Daybreak.app Payload/Daybreak.app
ditto -c -k --keepParent Payload "$variant.ipa"
shasum -a 256 "$variant.ipa" > "$variant.sha256"
python3 ../scripts/verify.py "$variant.ipa"

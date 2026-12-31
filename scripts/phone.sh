# Builds the test app and its test runner for a real iPhone. Both have to be signed before they can be installed.
set -euo pipefail
mkdir -p build/phone
python3 scripts/tones.py
for f in Recordings/*.flac; do afconvert -f WAVE -d LEI16@44100 -c 1 "$f" "App/Audio/$(basename "$f" .flac).wav"; done
xcodegen generate --spec phone.yml
xcodebuild build-for-testing -project Daybreak.xcodeproj -scheme Daybreak -configuration Release -derivedDataPath build/dd -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
pack() {
  rm -rf build/pack && mkdir -p build/pack/Payload
  ditto "build/dd/Build/Products/Release-iphoneos/$1.app" "build/pack/Payload/$1.app"
  ditto -c -k --keepParent build/pack/Payload "build/phone/$2.ipa"
}
# Lets a computer fetch the screenshots of a test.
plutil -replace UIFileSharingEnabled -bool YES build/dd/Build/Products/Release-iphoneos/DaybreakUITests-Runner.app/Info.plist
pack Daybreak DaybreakTest
pack DaybreakUITests-Runner DaybreakTestRunner
/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' build/dd/Build/Products/Release-iphoneos/*.app/Info.plist || true
ls -la build/phone

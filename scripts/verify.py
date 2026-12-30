"""Run on each unsigned device build, before publishing to the private repository."""
import plistlib, sys, zipfile
from pathlib import Path
ipa = Path(sys.argv[1])
root = "Payload/Daybreak.app/"
with zipfile.ZipFile(ipa) as z:
    assert z.testzip() is None
    info = plistlib.loads(z.read(root+"Info.plist"))
    for key in ("AlarmKit","Microphone","Camera","Motion","SpeechRecognition"):
        assert info.get("NS"+key+"UsageDescription"), key+" permission missing"
    assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"]
    assert z.getinfo(root+info["CFBundleExecutable"]).file_size > 0
    for name in "Pulse Beacon Silence Noise Pink Brown Rain Roof Surf Stream Breeze Fan Cabin Fire Heartbeat Drone Crickets Bell Clock Digital Harp Birds Chimes Glow Marimba March Arcade Siren Buzzer Rooster Groove".split():
        assert z.getinfo(root+name+".wav").file_size > 44
    assert "audio" in info["UIBackgroundModes"], "background audio missing"
    assert [i["UIApplicationShortcutItemType"] for i in info["UIApplicationShortcutItems"]] == ["daybreak://add"], "quick action missing"
    names = z.namelist()
    def intents(folder):
        """App Intents that iOS will find in a bundle."""
        found = b"".join(z.read(n) for n in names if n.startswith(folder+"Metadata.appintents/") and not n.endswith("/"))
        for name in ("OpenDaybreak","SetSleepTracking","PlaySleepSound","PauseSleepSound"):
            assert name.encode() in found, name+" missing in "+folder
    intents(root)
    assert not any("embedded.mobileprovision" in n or "_CodeSignature" in n for n in names), "archive is signed"
    assert not any("XCTest" in n or "UITests" in n for n in names), "test code packaged"
    # The app is native only. Any embedded framework would be an unexpected dependency.
    assert not any(n.startswith(root+"Frameworks/") and not n.endswith("/") for n in names), "embedded framework"
    extension = root+"PlugIns/DaybreakWidget.appex/"
    assert (extension+"Info.plist" in z.namelist()) == ("Widgets" in ipa.name)
    if "Widgets" in ipa.name:
        widget = plistlib.loads(z.read(extension+"Info.plist"))
        assert widget["CFBundleIdentifier"].startswith(info["CFBundleIdentifier"]+".")
        assert widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
        intents(extension)
    print(ipa.name, "validated", info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])

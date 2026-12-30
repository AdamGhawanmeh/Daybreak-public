# Prints the id of an available iPhone simulator on iOS 26 or later.
xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for version,devices in json.load(sys.stdin)["devices"].items() if "iOS" in version and int(version.split("iOS-")[-1].split("-")[0]) >= 26 for d in devices if d["name"].startswith("iPhone")))'

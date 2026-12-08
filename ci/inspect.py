"""Salt okunur: App ID yetenekleri ve mevcut profillerdeki iCloud / App Group yetkileri."""
import base64, re, sys, urllib.parse
sys.path.insert(0, "ci")
from signing import api  # noqa: E402

for ident in ["com.hafifdombilimsi.ajan", "com.hafifdombilimsi.ajan.widgets"]:
    b = [x for x in api("GET", f"/v1/bundleIds?filter[identifier]={ident}")["data"] if x["attributes"]["identifier"] == ident][0]
    caps = api("GET", f"/v1/bundleIds/{b['id']}/bundleIdCapabilities")["data"]
    print(ident, "yetenekler:")
    for c in caps:
        print("   ", c["attributes"]["capabilityType"], c["attributes"].get("settings") or "")
for name in ["Ajan CI APP", "Ajan CI WIDGET"]:
    for p in api("GET", f"/v1/profiles?filter[name]={urllib.parse.quote(name)}&limit=5")["data"]:
        raw = base64.b64decode(p["attributes"]["profileContent"]).decode("latin-1")
        ent = raw[raw.find("<key>Entitlements</key>"):]
        ent = ent[:ent.find("</dict>")]
        keys = re.findall(r"<key>([^<]+)</key>", ent)
        print(name, p["attributes"]["profileState"], "yetkiler:", keys)
        print("   iCloud kapsayıcıları:", re.findall(r"iCloud\.[A-Za-z0-9.\-]+", ent))

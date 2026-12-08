#!/usr/bin/env python3
"""CI imzalama: App Store Connect API ile geçici dağıtım sertifikası ve App Store profilleri.

Kullanım:
  signing.py setup   -> sertifika + profiller oluşturur, anahtarlığa ve profil klasörüne kurar
  signing.py cleanup -> bu çalışmada oluşturulan profilleri siler, sertifikayı iptal eder

Ortam: ASC_KEY_PATH, ASC_KEY_ID_CLEAN, ASC_ISSUER_ID_CLEAN, RUNNER_TEMP, GITHUB_RUN_ID, GITHUB_ENV
Sertifikanın iptal edilmesi, TestFlight'a yüklenmiş build'leri etkilemez.
"""
import base64, json, os, pathlib, subprocess, sys, time, urllib.error, urllib.request
import jwt

BUNDLES = {"com.hafifdombilimsi.ajan": "APP", "com.hafifdombilimsi.ajan.widgets": "WIDGET"}
TMP = pathlib.Path(os.environ["RUNNER_TEMP"]) / "signing"
STATE = TMP / "state.json"
RUN = os.environ.get("GITHUB_RUN_ID", "local")


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID_CLEAN"], "iat": now, "exp": now + 900,
                       "aud": "appstoreconnect-v1"}, key, algorithm="ES256",
                      headers={"kid": os.environ["ASC_KEY_ID_CLEAN"], "typ": "JWT"})


def api(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token(),
                                          "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"::error::{method} {path} -> {e.code} {e.read().decode()[:800]}")


def sh(*args, **kw):
    return subprocess.run(args, check=True, **kw)


def setup():
    TMP.mkdir(parents=True, exist_ok=True)
    key, csr = TMP / "dist.key", TMP / "dist.csr"
    sh("openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", str(key), "-out", str(csr),
       "-subj", f"/CN=Ajan CI {RUN}/emailAddress=ci@example.invalid")
    cert = api("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr.read_text()}}})["data"]
    state = {"certificate": cert["id"], "profiles": []}
    STATE.write_text(json.dumps(state))
    der = TMP / "dist.cer"
    der.write_bytes(base64.b64decode(cert["attributes"]["certificateContent"]))
    pem = TMP / "dist.pem"
    sh("openssl", "x509", "-inform", "DER", "-in", str(der), "-out", str(pem))
    p12 = TMP / "dist.p12"
    sh("openssl", "pkcs12", "-export", "-legacy", "-inkey", str(key), "-in", str(pem), "-out", str(p12),
       "-passout", "pass:ci")

    kc = TMP / "ci.keychain-db"
    sh("security", "create-keychain", "-p", "ci", str(kc))
    sh("security", "set-keychain-settings", "-lut", "21600", str(kc))
    sh("security", "unlock-keychain", "-p", "ci", str(kc))
    sh("security", "import", str(p12), "-k", str(kc), "-P", "ci", "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    sh("security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", "ci", str(kc),
       stdout=subprocess.DEVNULL)
    existing = subprocess.run(["security", "list-keychains", "-d", "user"], capture_output=True, text=True).stdout
    sh("security", "list-keychains", "-d", "user", "-s", str(kc),
       *[l.strip().strip('"') for l in existing.splitlines() if l.strip()])

    dirs = [pathlib.Path.home() / "Library/MobileDevice/Provisioning Profiles",
            pathlib.Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"]
    for d in dirs:
        d.mkdir(parents=True, exist_ok=True)
    env_lines = [f"CI_KEYCHAIN={kc}"]
    export_profiles = {}
    for ident, label in BUNDLES.items():
        found = api("GET", f"/v1/bundleIds?filter[identifier]={ident}")["data"]
        found = [b for b in found if b["attributes"]["identifier"] == ident]
        if not found:
            sys.exit(f"::error::Bundle ID kayıtlı değil: {ident}")
        name = f"Ajan CI {label} {RUN}"
        prof = api("POST", "/v1/profiles", {"data": {"type": "profiles",
            "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": found[0]["id"]}},
                              "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]
        state["profiles"].append(prof["id"])
        STATE.write_text(json.dumps(state))
        content = base64.b64decode(prof["attributes"]["profileContent"])
        for d in dirs:
            (d / f"{prof['attributes']['uuid']}.mobileprovision").write_bytes(content)
        env_lines.append(f"{label}_PROFILE_NAME={name}")
        export_profiles[ident] = name
        print("Profil hazır:", ident)

    plist = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
             "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">",
             "<plist version=\"1.0\"><dict>",
             "<key>method</key><string>app-store-connect</string>",
             "<key>destination</key><string>export</string>",
             "<key>signingStyle</key><string>manual</string>",
             "<key>signingCertificate</key><string>Apple Distribution</string>",
             f"<key>teamID</key><string>{os.environ['APPLE_TEAM_ID']}</string>",
             "<key>manageAppVersionAndBuildNumber</key><false/>",
             "<key>provisioningProfiles</key><dict>"]
    plist += [f"<key>{k}</key><string>{v}</string>" for k, v in export_profiles.items()]
    plist += ["</dict></dict></plist>"]
    (TMP / "ExportOptions.plist").write_text("\n".join(plist))
    env_lines.append(f"EXPORT_OPTIONS={TMP / 'ExportOptions.plist'}")
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write("\n".join(env_lines) + "\n")
    print("İmzalama hazır.")


def cleanup():
    if not STATE.exists():
        print("Temizlenecek bir şey yok.")
        return
    state = json.loads(STATE.read_text())
    for pid in state.get("profiles", []):
        try:
            api("DELETE", f"/v1/profiles/{pid}")
        except SystemExit as e:
            print(e)
    if state.get("certificate"):
        try:
            api("DELETE", f"/v1/certificates/{state['certificate']}")
            print("Geçici sertifika iptal edildi.")
        except SystemExit as e:
            print(e)


if __name__ == "__main__":
    {"setup": setup, "cleanup": cleanup}[sys.argv[1]]()

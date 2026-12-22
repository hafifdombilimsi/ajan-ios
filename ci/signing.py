#!/usr/bin/env python3
"""CI imzalama: App Store Connect API ile geçici dağıtım sertifikası ve App Store profilleri.

Kullanım:
  signing.py setup   -> kalıcı sertifikayı ve profilleri bulur (yoksa bir kez oluşturur) ve kurar
  signing.py cleanup -> geçici dosyaları siler (hiçbir şeyi iptal etmez)

Ortam: ASC_KEY_PATH, ASC_KEY_ID_CLEAN, ASC_ISSUER_ID_CLEAN, RUNNER_TEMP, GITHUB_RUN_ID, GITHUB_ENV
"""
import base64, json, os, pathlib, subprocess, sys, time, urllib.error, urllib.parse, urllib.request
import jwt

BUNDLES = {"com.hafifdombilimsi.ajan": "APP", "com.hafifdombilimsi.ajan.widgets": "WIDGET",
           "com.hafifdombilimsi.ajan.share": "SHARE"}
TMP = pathlib.Path(os.environ["RUNNER_TEMP"]) / "signing"
RUN = os.environ.get("GITHUB_RUN_ID", "local")


APP_GROUP = "group.com.hafifdombilimsi.ajan"
CLOUD = "iCloud.com.hafifdombilimsi.ajan"


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID_CLEAN"], "iat": now, "exp": now + 900,
                       "aud": "appstoreconnect-v1"}, key, algorithm="ES256",
                      headers={"kid": os.environ["ASC_KEY_ID_CLEAN"], "typ": "JWT"})


def api(method, path, body=None):  # noqa: D401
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


def modulus(args):
    out = subprocess.run(["openssl", *args, "-noout", "-modulus"], capture_output=True, text=True, check=True).stdout
    return out.strip().split("=", 1)[-1]


def setup():
    """Kalıcı dağıtım sertifikası: özel anahtar repoda şifreli durur (ci/dist-key.enc),
    şifresi API anahtarından türetilir. Sertifika ve profiller bir kez oluşturulur, sonra
    her derlemede yeniden kullanılır; hiçbir şey iptal edilmez."""
    TMP.mkdir(parents=True, exist_ok=True)
    key = TMP / "dist.key"
    password = subprocess.run(["shasum", "-a", "256", os.environ["ASC_KEY_PATH"]],
                              capture_output=True, text=True, check=True).stdout.split()[0]
    dec = subprocess.run(["openssl", "enc", "-d", "-aes-256-cbc", "-pbkdf2", "-iter", "200000",
                          "-in", "ci/dist-key.enc", "-out", str(key), "-pass", "pass:" + password])
    if dec.returncode != 0:
        sys.exit("::error::İmza anahtarı çözülemedi. ASC_KEY_P8 değişmiş olabilir; ci/dist-key.enc yeniden üretilmeli.")
    key_mod = modulus(["rsa", "-in", str(key)])

    # Bu anahtara ait mevcut sertifikayı bul, yoksa bir kez oluştur
    cert = None
    certs = api("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION,IOS_DISTRIBUTION&limit=200")["data"]
    for c in certs:
        der = TMP / "candidate.cer"
        der.write_bytes(base64.b64decode(c["attributes"]["certificateContent"]))
        if modulus(["x509", "-inform", "DER", "-in", str(der)]) == key_mod:
            cert = c
            print("Kalıcı sertifika bulundu:", c["id"])
            break
    if cert is None:
        csr = TMP / "dist.csr"
        sh("openssl", "req", "-new", "-key", str(key), "-out", str(csr), "-subj", "/CN=Ajan CI")
        cert = api("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {
            "certificateType": "DISTRIBUTION", "csrContent": csr.read_text()}}})["data"]
        print("Kalıcı sertifika oluşturuldu (bir kerelik):", cert["id"])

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
    key.unlink()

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
        if label == "APP":
            caps = [c["attributes"]["capabilityType"]
                    for c in api("GET", f"/v1/bundleIds/{found[0]['id']}/bundleIdCapabilities")["data"]]
            if "PUSH_NOTIFICATIONS" not in caps:
                # iCloud eşitlemesinin anlık bildirimleri için; profil yeniden oluşturulur
                api("POST", "/v1/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities",
                    "attributes": {"capabilityType": "PUSH_NOTIFICATIONS"},
                    "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": found[0]["id"]}}}}})
                print("Push bildirimleri yeteneği açıldı:", ident)
        name = f"Ajan CI {label}"
        prof = None
        for p in api("GET", f"/v1/profiles?filter[name]={urllib.parse.quote(name)}&limit=20")["data"]:
            linked = api("GET", f"/v1/profiles/{p['id']}/certificates")["data"]
            content_raw = base64.b64decode(p["attributes"].get("profileContent") or "")
            has_group = APP_GROUP.encode() in content_raw
            if label == "APP":
                has_group = has_group and b"aps-environment" in content_raw and CLOUD.encode() in content_raw
            if p["attributes"]["profileState"] == "ACTIVE" and any(c["id"] == cert["id"] for c in linked) and has_group:
                prof = p
                print("Profil yeniden kullanılıyor:", name)
            else:
                api("DELETE", f"/v1/profiles/{p['id']}")
                print("Eski profil silindi:", name)
        if prof is None:
            prof = api("POST", "/v1/profiles", {"data": {"type": "profiles",
                "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
                "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": found[0]["id"]}},
                                  "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]
            print("Profil oluşturuldu:", name)
            if APP_GROUP.encode() not in base64.b64decode(prof["attributes"]["profileContent"]):
                sys.exit(f"::error::{ident} profilinde App Group yok. developer.apple.com > Identifiers'da "
                         f"{APP_GROUP} oluşturulup bu App ID'de App Groups açılmalı.")
        content = base64.b64decode(prof["attributes"]["profileContent"])
        for d in dirs:
            (d / f"{prof['attributes']['uuid']}.mobileprovision").write_bytes(content)
        env_lines.append(f"{label}_PROFILE_NAME={name}")
        export_profiles[ident] = name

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
    """Sertifika ve profiller kalıcıdır; sadece geçici dosyalar silinir."""
    for f in TMP.glob("*"):
        f.unlink()
    print("Geçici imza dosyaları silindi.")


if __name__ == "__main__":
    {"setup": setup, "cleanup": cleanup}[sys.argv[1]]()

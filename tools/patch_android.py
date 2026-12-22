from pathlib import Path

m = Path("android/app/src/main/AndroidManifest.xml")
txt = m.read_text()
perms = (
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.RECORD_AUDIO"/>\n'
)
if "android.permission.INTERNET" not in txt:
    txt = txt.replace("<application", perms + "    <application", 1)
if "usesCleartextTraffic" not in txt:
    txt = txt.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
txt = txt.replace('android:label="astra_command_pro"', 'android:label="Astra Command Pro"')

stt = '        <intent><action android:name="android.speech.RecognitionService" /></intent>\n'
if "RecognitionService" not in txt:
    if "<queries>" in txt:
        txt = txt.replace("<queries>", "<queries>\n" + stt, 1)
    else:
        txt = txt.replace("</manifest>", f"    <queries>\n{stt}    </queries>\n</manifest>", 1)
m.write_text(txt)

kts = Path("android/app/build.gradle.kts")
if kts.exists():
    s = kts.read_text().replace("minSdk = flutter.minSdkVersion", "minSdk = 24")
    if Path("android/key.properties").exists():
        s = "import java.util.Properties\nimport java.io.FileInputStream\n" + s
        sc = """    signingConfigs {
        create("release") {
            val kp = Properties()
            kp.load(FileInputStream(rootProject.file("key.properties")))
            keyAlias = kp.getProperty("keyAlias")
            keyPassword = kp.getProperty("keyPassword")
            storeFile = file(kp.getProperty("storeFile"))
            storePassword = kp.getProperty("storePassword")
        }
    }
    buildTypes {"""
        assert "    buildTypes {" in s, "buildTypes block not found"
        assert 'signingConfig = signingConfigs.getByName("debug")' in s, "debug signingConfig not found"
        s = s.replace("    buildTypes {", sc, 1)
        s = s.replace(
            'signingConfig = signingConfigs.getByName("debug")',
            'signingConfig = signingConfigs.getByName("release")',
            1,
        )
    kts.write_text(s)
    print("PATCHED_GRADLE_KTS_OK")
else:
    g = Path("android/app/build.gradle")
    if g.exists():
        g.write_text(g.read_text().replace("minSdkVersion flutter.minSdkVersion", "minSdkVersion 24"))
        print("PATCHED_GRADLE_GROOVY_OK")

# === ASTRA_V31_MEDIA_PERMS ===
def _ensure_v31_perms():
    from pathlib import Path as _P
    xf = _P("android/app/src/main/AndroidManifest.xml")
    if not xf.exists(): return
    xml = xf.read_text()
    perms = ['<uses-permission android:name="android.permission.CAMERA"/>', '<uses-permission android:name="android.permission.RECORD_AUDIO"/>', '<uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>', '<uses-permission android:name="android.permission.READ_MEDIA_VIDEO"/>', '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>', '<uses-feature android:name="android.hardware.camera" android:required="false"/>']
    ins = [p for p in perms if p.split('android:name="')[1].split('"')[0] not in xml]
    if ins and "<application" in xml: xml = xml.replace("<application", "    " + "\n    ".join(ins) + "\n    <application", 1)
    if "IMAGE_CAPTURE" not in xml:
        qb = '<intent><action android:name="android.media.action.IMAGE_CAPTURE" /></intent><intent><action android:name="android.intent.action.GET_CONTENT" /><data android:mimeType="*/*" /></intent>'
        xml = xml.replace("</queries>", qb + "</queries>", 1) if "</queries>" in xml else xml.replace("</manifest>", f"<queries>{qb}</queries></manifest>", 1)
    xf.write_text(xml)
_ensure_v31_perms()

# ASTRA_CLEARTEXT_GUARD: allow direct Tailscale WireGuard IP (100.71.59.44:8100) failover
def _ensure_cleartext_manifest():
    from pathlib import Path
    mp = Path("android/app/src/main/AndroidManifest.xml")
    if not mp.is_file():
        return
    txt = mp.read_text()
    if 'usesCleartextTraffic="true"' in txt:
        return
    if 'usesCleartextTraffic="false"' in txt:
        txt = txt.replace('usesCleartextTraffic="false"', 'usesCleartextTraffic="true"')
    elif "<application" in txt:
        txt = txt.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
    mp.write_text(txt)
    print("CLEARTEXT_MANIFEST_OK")

_ensure_cleartext_manifest()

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

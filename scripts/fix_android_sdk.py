import os, re, shutil, subprocess
from pathlib import Path

def pick_verified_ndk():
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "/usr/local/lib/android/sdk")
    ndk_root = sdk / "ndk"
    def valid_ndks():
        if not ndk_root.is_dir(): return []
        out = [d for d in ndk_root.iterdir() if d.is_dir() and (d / "source.properties").is_file() and (d / "toolchains").is_dir()]
        return sorted(out, key=lambda d: tuple(int(x) for x in re.findall(r"\d+", d.name) or ["0"]), reverse=True)
    ndks = valid_ndks()
    if ndks:
        print(f"USING_PREINSTALLED_NDK: {ndks[0].name}")
        return ndks[0].name
    sm = sdk / "cmdline-tools/latest/bin/sdkmanager"
    sm_bin = str(sm) if sm.is_file() else shutil.which("sdkmanager")
    target = "27.2.12479018"
    if sm_bin:
        for i in range(1, 4):
            shutil.rmtree(ndk_root / ".temp", ignore_errors=True)
            shutil.rmtree(ndk_root / target, ignore_errors=True)
            r = subprocess.run([sm_bin, "--install", f"ndk;{target}"], input="y\n", text=True)
            if r.returncode == 0 and (ndk_root / target / "source.properties").is_file():
                print(f"INSTALLED_NDK_OK (try {i}): {target}")
                return target
    return ""

NDK_VER = pick_verified_ndk()
NDK_KTS = f'\n            ext.javaClass.methods.firstOrNull {{ it.name == "setNdkVersion" && it.parameterTypes.size == 1 && it.parameterTypes[0] == String::class.java }}?.invoke(ext, "{NDK_VER}")' if NDK_VER else ""
NDK_GRV = f'\n        if (ext != null) {{ ext.ndkVersion = "{NDK_VER}" }}' if NDK_VER else ""

KTS_HOOK = f'\n// ASTRA_SDK36_FIX\nsubprojects {{\n    val bumpCompileSdk: () -> Unit = {{\n        extensions.findByName("android")?.let {{ ext ->\n            val getter = ext.javaClass.methods.firstOrNull {{ it.name == "getCompileSdk" && it.parameterTypes.isEmpty() }}\n            val cur = (getter?.invoke(ext) as? Number)?.toInt() ?: 0\n            if (cur < 36) {{\n                val setter = ext.javaClass.methods.firstOrNull {{ it.name == "setCompileSdk" && it.parameterTypes.size == 1 && (it.parameterTypes[0] == Int::class.javaPrimitiveType || it.parameterTypes[0] == Int::class.javaObjectType) }}\n                if (setter != null) setter.invoke(ext, 36) else ext.javaClass.methods.firstOrNull {{ it.name == "compileSdkVersion" && it.parameterTypes.size == 1 && it.parameterTypes[0] == Int::class.javaPrimitiveType }}?.invoke(ext, 36)\n            }}{NDK_KTS}\n        }}\n    }}\n    if (state.executed) bumpCompileSdk() else afterEvaluate {{ bumpCompileSdk() }}\n}}\n'
GROOVY_HOOK = f"\n// ASTRA_SDK36_FIX\nsubprojects {{\n    def bumpCompileSdk = {{ proj ->\n        def ext = proj.extensions.findByName('android')\n        if (ext != null) {{\n            def cur = ext.hasProperty('compileSdk') ? ext.compileSdk : null\n            if (cur == null || (cur instanceof Number && cur < 36)) {{ ext.compileSdk = 36 }}\n        }}{NDK_GRV}\n    }}\n    if (project.state.executed) {{ bumpCompileSdk(project) }} else {{ afterEvaluate {{ bumpCompileSdk(project) }} }}\n}}\n"

for rel, hook in (("android/build.gradle.kts", KTS_HOOK), ("android/build.gradle", GROOVY_HOOK)):
    p = Path(rel)
    if p.exists():
        txt = p.read_text()
        if "ASTRA_SDK36_FIX" not in txt:
            p.write_text(txt + "\n" + hook); print(f"PATCHED: {rel}")
        break

if NDK_VER:
    for ap in (Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")):
        if ap.exists():
            s = ap.read_text()
            s2 = re.sub(r'ndkVersion\s*=\s*flutter\.ndkVersion', f'ndkVersion = "{NDK_VER}"', s)
            s2 = re.sub(r'ndkVersion\s+flutter\.ndkVersion', f'ndkVersion "{NDK_VER}"', s2)
            if s2 != s: ap.write_text(s2); print(f"PINNED_APP_NDK: {ap} -> {NDK_VER}")

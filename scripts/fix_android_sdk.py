from pathlib import Path

KTS_HOOK = '\n// ASTRA_SDK36_FIX\nsubprojects {\n    val bumpCompileSdk: () -> Unit = {\n        extensions.findByName("android")?.let { ext ->\n            val getter = ext.javaClass.methods.firstOrNull {\n                it.name == "getCompileSdk" && it.parameterTypes.isEmpty()\n            }\n            val cur = (getter?.invoke(ext) as? Number)?.toInt() ?: 0\n            if (cur < 36) {\n                val setter = ext.javaClass.methods.firstOrNull {\n                    it.name == "setCompileSdk" && it.parameterTypes.size == 1 &&\n                        (it.parameterTypes[0] == Int::class.javaPrimitiveType ||\n                            it.parameterTypes[0] == Int::class.javaObjectType)\n                }\n                if (setter != null) {\n                    setter.invoke(ext, 36)\n                } else {\n                    ext.javaClass.methods.firstOrNull {\n                        it.name == "compileSdkVersion" && it.parameterTypes.size == 1 &&\n                            it.parameterTypes[0] == Int::class.javaPrimitiveType\n                    }?.invoke(ext, 36)\n                }\n            }\n        }\n    }\n    if (state.executed) bumpCompileSdk() else afterEvaluate { bumpCompileSdk() }\n}\n'
GROOVY_HOOK = "\n// ASTRA_SDK36_FIX\nsubprojects {\n    def bumpCompileSdk = { proj ->\n        def ext = proj.extensions.findByName('android')\n        if (ext != null) {\n            def cur = ext.hasProperty('compileSdk') ? ext.compileSdk : null\n            if (cur == null || (cur instanceof Number && cur < 36)) {\n                ext.compileSdk = 36\n            }\n        }\n    }\n    if (project.state.executed) {\n        bumpCompileSdk(project)\n    } else {\n        afterEvaluate { bumpCompileSdk(project) }\n    }\n}\n"

kts = Path("android/build.gradle.kts")
groovy = Path("android/build.gradle")

if kts.exists():
    txt = kts.read_text()
    if "ASTRA_SDK36_FIX" not in txt:
        kts.write_text(txt + "\n" + KTS_HOOK)
        print("PATCHED: android/build.gradle.kts")
elif groovy.exists():
    txt = groovy.read_text()
    if "ASTRA_SDK36_FIX" not in txt:
        groovy.write_text(txt + "\n" + GROOVY_HOOK)
        print("PATCHED: android/build.gradle")
else:
    print("WARN: No android/build.gradle(.kts) found")

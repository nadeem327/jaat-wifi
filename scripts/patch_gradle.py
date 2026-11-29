import os
# Flutter >= 3.29 -> Kotlin DSL (build.gradle.kts); older -> Groovy (build.gradle)
for f in ["android/app/build.gradle.kts", "android/app/build.gradle"]:
    if os.path.exists(f):
        s = open(f).read()
        if f.endswith(".kts"):
            # Kotlin DSL: java.util.Properties must be imported at top
            if "import java.util.Properties" not in s:
                s = "import java.util.Properties\n" + s
            # key.properties + keystore live at android/ (project root), not android/app/
            sig = """
    signingConfigs {
        create("release") {
            val ks = rootProject.file("key.properties")
            if (ks.exists()) {
                val kp = Properties()
                kp.load(ks.inputStream())
                storeFile = rootProject.file(kp.getProperty("storeFile"))
                storePassword = kp.getProperty("storePassword")
                keyAlias = kp.getProperty("keyAlias")
                keyPassword = kp.getProperty("keyPassword")
            }
            // v1+v2+v3 teeno schemes force — har Android installer par verify ho
            // (v2-only kabhi "NO_CERTIFICATES / digest did not verify" deta hai)
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }
"""
            s = s.replace("    buildTypes {", sig + "    buildTypes {", 1)
            old = 'signingConfig = signingConfigs.getByName("debug")'
            new = ('signingConfig = signingConfigs.getByName("release")\n'
                   '            isMinifyEnabled = true\n'
                   '            isShrinkResources = true\n'
                   '            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")')
        else:
            sig = """
    signingConfigs {
        release {
            def ks = rootProject.file("key.properties")
            if (ks.exists()) {
                def kp = new Properties()
                kp.load(new FileInputStream(ks))
                storeFile rootProject.file(kp['storeFile'])
                storePassword kp['storePassword']
                keyAlias kp['keyAlias']
                keyPassword kp['keyPassword']
            }
        }
        enableV1Signing true
        enableV2Signing true
        enableV3Signing true
    }
"""
            s = s.replace("    buildTypes {", sig + "    buildTypes {", 1)
            old = "signingConfig signingConfigs.debug"
            new = ("signingConfig signingConfigs.release\n"
                   "            minifyEnabled true\n"
                   "            shrinkResources true\n"
                   "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'")
        if old not in s:
            print("WARN: template pattern not found in", f)
        s = s.replace(old, new, 1)
        # size: English resources only. ABI filtering yahan nahi — split build se conflict karta hai.
        if f.endswith(".kts"):
            s = s.replace("    defaultConfig {\n",
                "    defaultConfig {\n"
                "        resourceConfigurations += listOf(\"en\")\n", 1)
        else:
            s = s.replace("    defaultConfig {\n",
                "    defaultConfig {\n"
                "        resConfigs 'en'\n", 1)
        # desugaring for flutter_local_notifications
        if "isCoreLibraryDesugaringEnabled" not in s and "coreLibraryDesugaringEnabled" not in s:
            s = s.replace("compileOptions {", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", 1)
        if "coreLibraryDesugaring(" not in s:
            # dependency append — template ke andar match par bharosa NAHI
            # (multiple dependencies{} blocks Gradle mein merge ho jaate hain)
            s += ("\ndependencies {\n"
                  "    coreLibraryDesugaring(\"com.android.tools:desugar_jdk_libs:2.1.4\")\n"
                  "    implementation(\"androidx.core:core-ktx:1.13.1\")\n"
                  "}\n")
        open(f, "w").write(s)
        print("patched", f)
        break
else:
    raise SystemExit("ERROR: no android/app/build.gradle(.kts) found")

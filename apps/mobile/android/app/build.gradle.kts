import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProperties = Properties()
val signingFile = rootProject.file("key.properties")
if (signingFile.exists()) signingProperties.load(FileInputStream(signingFile))

// Release signing must never fall back to the debug key silently: a
// debug-signed "release" artifact looks installable but can never be
// uploaded to Play and would strand users on a different signature.
// The only escape hatch is explicit and opt-in, for throwaway preview
// APKs:  flutter build apk --release \
//          --android-project-arg=allowDebugReleaseSigning=true
val allowDebugReleaseSigning =
    providers.gradleProperty("allowDebugReleaseSigning")
        .map { it.equals("true", ignoreCase = true) }
        .orElse(false)
        .get()

val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
if (signingFile.exists()) {
    val missing = requiredSigningKeys.filter { signingProperties.getProperty(it).isNullOrBlank() }
    if (missing.isNotEmpty()) {
        throw GradleException(
            "android/key.properties is missing required keys: ${missing.joinToString(", ")}. " +
                "Refusing to configure a release build with incomplete signing."
        )
    }
    val store = file(signingProperties.getProperty("storeFile"))
    if (!store.exists()) {
        throw GradleException(
            "Release keystore not found at ${store.absolutePath} (storeFile in android/key.properties)."
        )
    }
}

// Fail only when a release packaging task is actually requested, so
// debug/profile builds and `flutter analyze`/`flutter test` (which never
// run Gradle) keep working on a machine without the release keystore.
gradle.taskGraph.whenReady {
    val releasePackaging = allTasks.any { task ->
        task.name.contains("Release") &&
            (task.name.startsWith("assemble") || task.name.startsWith("bundle") ||
                task.name.startsWith("package") || task.name.startsWith("sign"))
    }
    if (releasePackaging && !signingFile.exists() && !allowDebugReleaseSigning) {
        throw GradleException(
            "Release build requested but android/key.properties is missing. " +
                "Refusing to sign a release artifact with the debug key. " +
                "Provide key.properties (CI injects it from secrets), or pass " +
                "--android-project-arg=allowDebugReleaseSigning=true for a " +
                "throwaway preview build that will never reach Play."
        )
    }
}

android {
    namespace = "com.beyondtrack.attendance"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.beyondtrack.attendance"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // R8 code shrinking + resource shrinking. Keep rules live in
            // proguard-rules.pro and are documented there; the first R8
            // release must be device-smoke-tested before Play rollout.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (signingFile.exists()) {
                signingConfigs.create("shorebirdRelease") {
                    keyAlias = signingProperties["keyAlias"] as String
                    keyPassword = signingProperties["keyPassword"] as String
                    storeFile = file(signingProperties["storeFile"] as String)
                    storePassword = signingProperties["storePassword"] as String
                    storeType = "JKS"
                }
                signingConfig = signingConfigs.getByName("shorebirdRelease")
            } else if (allowDebugReleaseSigning) {
                // Explicit preview-only opt-in (see top of file). Never
                // reachable by accident: the task-graph guard above fails
                // release packaging without key.properties otherwise.
                signingConfig = signingConfigs.getByName("debug")
            }
            // No key.properties and no opt-in: no signingConfig at all, and
            // the task-graph guard fails the build with a clear message
            // instead of silently producing a debug-signed release.
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Ramadan alternate icon: the 1024 PNG ships as base64 text
// (src/main/ramadan-icon.png.b64) because the GitHub connector only
// pushes UTF-8 snapshots. Decode + resize into generated mipmaps
// before resources merge; the activity-alias points at them.
val ramadanResDir = layout.buildDirectory.dir("generated/ramadan/res").get().asFile
val generateRamadanIcon by tasks.registering {
    val source = file("src/main/ramadan-icon.png.b64")
    inputs.file(source)
    outputs.dir(ramadanResDir)
    doLast {
        val bytes = java.util.Base64.getMimeDecoder()
            .decode(source.readText())
        val image = javax.imageio.ImageIO.read(bytes.inputStream())
            ?: throw GradleException("Ramadan icon PNG could not be decoded")
        val densities = mapOf(
            "mipmap-mdpi" to 48, "mipmap-hdpi" to 72,
            "mipmap-xhdpi" to 96, "mipmap-xxhdpi" to 144,
            "mipmap-xxxhdpi" to 192
        )
        for ((dir, px) in densities) {
            val outDir = ramadanResDir.resolve(dir)
            outDir.mkdirs()
            val scaled = java.awt.image.BufferedImage(
                px, px, java.awt.image.BufferedImage.TYPE_INT_ARGB
            )
            val g = scaled.createGraphics()
            g.setRenderingHint(
                java.awt.RenderingHints.KEY_INTERPOLATION,
                java.awt.RenderingHints.VALUE_INTERPOLATION_BILINEAR
            )
            g.drawImage(image, 0, 0, px, px, null)
            g.dispose()
            javax.imageio.ImageIO.write(
                scaled, "png", outDir.resolve("ic_launcher_ramadan.png")
            )
        }
    }
}
android {
    sourceSets {
        getByName("main") {
            res.srcDir(ramadanResDir)
        }
    }
}
tasks.named("preBuild") { dependsOn(generateRamadanIcon) }
// Resource merging must not run before the generated mipmaps exist,
// otherwise AAPT fails on @mipmap/ic_launcher_ramadan.
tasks.matching { it.name.startsWith("merge") && it.name.contains("Resources") }
    .configureEach { dependsOn(generateRamadanIcon) }

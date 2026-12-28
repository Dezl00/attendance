allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    // file_picker 11 assumes AGP 9 always compiles Kotlin, but this app uses
    // Flutter's legacy Kotlin mode (android.builtInKotlin=false in
    // gradle.properties), and file_picker skips applying kotlin-android on
    // AGP 9+, so nothing compiles its Kotlin sources. Applying
    // org.jetbrains.kotlin.android here does not help either: on AGP 9 KGP
    // defers to built-in Kotlin and registers no KotlinCompile tasks while
    // built-in Kotlin is globally off (Actions run #48). The supported
    // per-module opt-in is AGP's com.android.built-in-kotlin plugin, applied
    // to this module only, right after its Android library plugin.
    // https://github.com/vicajilau/flutter_file_picker/issues/2200
    // https://developer.android.com/build/migrate-to-built-in-kotlin
    //
    // This patch is deliberately loud, not silent: if a future AGP /
    // file_picker / Flutter upgrade changes the assumptions, configuration
    // fails here with the reason instead of producing an APK whose file
    // picker crashes at runtime. When android.builtInKotlin flips to true
    // (or the property disappears), delete this whole block, the
    // settings.gradle.kts built-in-kotlin declaration, and the
    // gradle.properties flag together, then rebuild and test file picking.
    if (name == "file_picker") {
        if (providers.gradleProperty("android.builtInKotlin").orNull == "false") {
            pluginManager.withPlugin("com.android.library") {
                apply(plugin = "com.android.built-in-kotlin")
            }
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
            afterEvaluate {
                val kotlinTasks = tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>()
                val kotlinTaskNames = tasks.names.filter {
                    it.startsWith("compile") && it.endsWith("Kotlin")
                }
                if (kotlinTasks.toList().isEmpty() && kotlinTaskNames.isEmpty()) {
                    throw GradleException(
                        "file_picker Kotlin patch did not take effect: no KotlinCompile " +
                            "tasks in :file_picker. The plugin/AGP layout changed; fix or " +
                            "remove the patch in android/build.gradle.kts before shipping."
                    )
                }
            }
        } else {
            logger.lifecycle(
                "file_picker: android.builtInKotlin is not false, Kotlin patch skipped. " +
                    "If file picking breaks, revisit android/build.gradle.kts."
            )
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

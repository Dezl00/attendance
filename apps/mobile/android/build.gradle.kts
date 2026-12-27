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
    // gradle.properties). Compile its Android plugin explicitly.
    // https://github.com/vicajilau/flutter_file_picker/issues/2200
    //
    // This patch is deliberately loud, not silent: if a future AGP /
    // file_picker / Flutter upgrade changes the assumptions, configuration
    // fails here with the reason instead of producing an APK whose file
    // picker crashes at runtime. When android.builtInKotlin flips to true
    // (or the property disappears), delete this whole block and the
    // gradle.properties flag together, then rebuild and test file picking.
    if (name == "file_picker") {
        if (providers.gradleProperty("android.builtInKotlin").orNull == "false") {
            apply(plugin = "org.jetbrains.kotlin.android")
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
            }
            afterEvaluate {
                val kotlinTasks = tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>()
                if (kotlinTasks.toList().isEmpty()) {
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

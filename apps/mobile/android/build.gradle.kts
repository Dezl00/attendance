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
    // to this module only, right after its Android library plugin. That
    // registers compileReleaseKotlin (run #49), but the module's Java side
    // still defaults to 1.8, so both sides are pinned to 17 below or Kotlin
    // fails its JVM-target validation (Java 1.8 vs Kotlin 17).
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
            tasks.withType<org.gradle.api.tasks.compile.JavaCompile>().configureEach {
                sourceCompatibility = JavaVersion.VERSION_17.toString()
                targetCompatibility = JavaVersion.VERSION_17.toString()
            }
            afterEvaluate {
                // Re-set the extension after file_picker's own script ran:
                // AGP derives the Java compile task targets from here, and
                // without this they stay at the 1.8 default (run #49).
                extensions.findByType(
                    com.android.build.api.dsl.LibraryExtension::class.java
                )?.compileOptions?.apply {
                    sourceCompatibility = JavaVersion.VERSION_17
                    targetCompatibility = JavaVersion.VERSION_17
                }
            }
            // The loud check runs at projectsEvaluated, not afterEvaluate:
            // AGP registers the variant KotlinCompile tasks from its own
            // afterEvaluate/finalize callbacks, so checking in ours raced
            // them — run #49 saw compileReleaseKotlin, run #50 saw none and
            // failed configuration before compiling anything.
            val filePickerProject = this
            gradle.projectsEvaluated {
                val kotlinTaskNames = filePickerProject.tasks.names.filter {
                    it.startsWith("compile") && it.endsWith("Kotlin")
                }
                if (kotlinTaskNames.isEmpty()) {
                    throw GradleException(
                        "file_picker Kotlin patch did not take effect: no KotlinCompile " +
                            "tasks in :file_picker (compile tasks present: " +
                            filePickerProject.tasks.names
                                .filter { it.startsWith("compile") }
                                .sorted()
                                .joinToString(", ") +
                            "). The plugin/AGP layout changed; fix or remove the patch " +
                            "in android/build.gradle.kts before shipping."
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

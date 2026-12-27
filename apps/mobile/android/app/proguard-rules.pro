# R8 keep rules for the release build (isMinifyEnabled / isShrinkResources
# in build.gradle.kts). Most Flutter plugins ship their own consumer rules;
# the rules below cover only what this app reaches by reflection, manifest
# name, or generated code, so R8 cannot rename it away. Keep this list
# narrow: a broad "-keep class **" would silently disable obfuscation.
#
# IMPORTANT: the first R8 release must be smoke-tested on a real device
# (login, check-in, push, attachment open, file pick, secure-storage
# session restore) on an internal track before any Play rollout. R8
# failures only appear at runtime, never at build time.

# App entry point and its MethodChannel handlers (beyond/device_security,
# beyond/open_url, beyond/notification_sound). MainActivity is also named
# in AndroidManifest.xml.
-keep class com.beyondtrack.attendance.** { *; }

# GeneratedPluginRegistrant is generated into this package by the Flutter
# tool and registers every plugin class by name.
-keep class io.flutter.plugins.** { *; }

# Flutter embedding entry points reached from the engine/JNI side.
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugin.** { *; }

# Firebase (core + messaging) resolves components reflectively; its own
# consumer rules cover most of it, this guards the messaging entry points
# named in the merged manifest.
-keep class com.google.firebase.messaging.** { *; }
-keep class com.google.firebase.components.** { *; }

# flutter_secure_storage backs onto AndroidX Security Crypto, which
# reflectively instantiates keysets; renaming breaks stored sessions.
-keep class androidx.security.crypto.** { *; }

# sqflite native bridge classes are looked up by name from Dart FFI/JNI.
-keep class com.tekartik.sqflite.** { *; }

# Generic reflection metadata plugins rely on (Gson-style annotations,
# generic signatures) without keeping whole packages.
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# Known harmless warnings from plugin bytecode referencing optional
# desktop/JS classes that never ship in the Android artifact.
-dontwarn io.flutter.embedding.**
-dontwarn com.google.firebase.**

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Isolated, debug-only package for the Phase 4 time-injection device probe.
val phase4Probe = providers.gradleProperty("phase4Probe")
    .orElse(providers.gradleProperty("PHASE4PROBE"))
    .orElse(providers.environmentVariable("ORG_GRADLE_PROJECT_PHASE4PROBE")).orNull == "true"
val phase5Qa = providers.gradleProperty("phase5Qa")
    .orElse(providers.gradleProperty("PHASE5QA"))
    .orElse(providers.environmentVariable("ORG_GRADLE_PROJECT_PHASE5QA")).orNull == "true"
check(!(phase4Probe && phase5Qa)) { "Select only one isolated test package" }
val releaseStorePath = providers.environmentVariable("SPONTAN_KEYSTORE_PATH").orNull
val releaseStorePassword = providers.environmentVariable("SPONTAN_STORE_PASSWORD").orNull
val releaseKeyAlias = providers.environmentVariable("SPONTAN_KEY_ALIAS").orNull
val releaseKeyPassword = providers.environmentVariable("SPONTAN_KEY_PASSWORD").orNull
val hasReleaseSigning = listOf(releaseStorePath, releaseStorePassword, releaseKeyAlias, releaseKeyPassword)
    .all { !it.isNullOrBlank() }
gradle.taskGraph.whenReady {
    if ((phase4Probe || phase5Qa) && allTasks.any { it.name.contains("Release") }) {
        throw GradleException("Isolated QA packages are debug-only")
    }
    if (allTasks.any { it.project.path == ":app" && it.name.contains("Release") }) {
        if (!hasReleaseSigning || !file(releaseStorePath!!).isFile) {
            throw GradleException("Release requires an external signing keystore and all SPONTAN signing environment variables; debug signing is forbidden.")
        }
    }
}
tasks.configureEach {
    if ((phase4Probe || phase5Qa) && name.endsWith("GoogleServices")) enabled = false
}

android {
    if (phase4Probe) {
        sourceSets.getByName("debug").manifest.srcFile("src/phase4Probe/AndroidManifest.xml")
    }
    if (phase5Qa) {
        sourceSets.getByName("debug").manifest.srcFile("src/phase5Qa/AndroidManifest.xml")
    }
    namespace = "com.spontan.spontan"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = when {
            phase4Probe -> "com.spontan.spontan.phase4probe"
            phase5Qa -> "com.spontan.spontan.phase5qa"
            else -> "com.spontan.spontan"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("externalRelease") {
                storeFile = file(releaseStorePath!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }
    buildTypes {
        release {
            if (hasReleaseSigning) signingConfig = signingConfigs.getByName("externalRelease")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

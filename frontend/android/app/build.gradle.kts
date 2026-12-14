import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// TAQ-499: Play upload signing. android/key.properties (gitignored, never committed) names the
// upload keystore and its passwords: storeFile, storePassword, keyAlias, keyPassword. A prod
// release build refuses to run without it, so a Play upload can never be signed with the debug key.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.example.tashil_real_estate"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TAQ-499: the store app id. Play refuses com.example.*; ae.tashilaqar.app is the prod Firebase
        // app 1:534001947779:android:6ae6cd3ce53bcb8e7ff7b6 (Play Integrity is registered there).
        // The Kotlin namespace stays com.example.tashil_real_estate (internal only).
        applicationId = "ae.tashilaqar.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // TAQ-252: Patrol runs the Dart tests in patrol_test/ through this instrumentation runner.
        testInstrumentationRunner = "pl.leancode.patrol.PatrolJUnitRunner"
        testInstrumentationRunnerArguments["clearPackageData"] = "true"
    }

    testOptions {
        execution = "ANDROIDX_TEST_ORCHESTRATOR"
    }

    // TAQ-252 / TAQ-499: `prod` is the store app (ae.tashilaqar.app in tashil-proptech-os, config in
    // src/prod/google-services.json, not committed; tool/build_android_prod.sh fetches it). `dev` is a separate app id registered only in tashil-aqar-dev, with its
    // own src/dev/google-services.json (not committed; tool/build_android_dev.sh fetches it).
    // pubspec.yaml sets `default-flavor: prod`, so builds without --flavor are unchanged.
    flavorDimensions += "env"
    productFlavors {
        create("prod") {
            dimension = "env"
        }
        create("dev") {
            dimension = "env"
            applicationId = "com.tashil.aqar.dev"
        }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // TAQ-499: the upload key when android/key.properties exists. Without it (dev QA APKs,
            // tool/build_android_dev.sh --release) the debug key, as before; a prod release stops below.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
    androidTestUtil("androidx.test:orchestrator:1.6.1")
    androidTestUtil("androidx.test.services:test-services:1.6.0")
}

// TAQ-252: a dev build must use the tashil-aqar-dev config. Without src/dev/google-services.json the
// google-services plugin would look at the prod app/google-services.json; stop before that.
val devGoogleServices = file("src/dev/google-services.json")
tasks.configureEach {
    if (name.startsWith("processDev") && name.endsWith("GoogleServices")) {
        doFirst {
            require(devGoogleServices.exists()) {
                "Missing android/app/src/dev/google-services.json. Run tool/build_android_dev.sh (TAQ-252)."
            }
            val text = devGoogleServices.readText()
            require(Regex("\"project_id\"\\s*:\\s*\"tashil-aqar-dev\"").containsMatchIn(text)) {
                "android/app/src/dev/google-services.json is not the tashil-aqar-dev config."
            }
            require(!text.contains("tashil-proptech-os")) {
                "android/app/src/dev/google-services.json mentions the prod project."
            }
            require(text.contains("\"com.tashil.aqar.dev\"")) {
                "android/app/src/dev/google-services.json has no client for com.tashil.aqar.dev."
            }
        }
    }
}

// TAQ-499: a prod release (Play upload) must use the upload key and the ae.tashilaqar.app config.
gradle.taskGraph.whenReady {
    if (allTasks.any { it.project == project && it.name.contains("ProdRelease") }) {
        if (!keystorePropertiesFile.exists()) {
            throw GradleException(
                "A prod release needs android/key.properties (upload keystore). Never sign a Play upload with the debug key (TAQ-499).",
            )
        }
    }
}

val prodGoogleServices = file("src/prod/google-services.json")
tasks.configureEach {
    if (name.startsWith("processProd") && name.endsWith("GoogleServices")) {
        doFirst {
            require(prodGoogleServices.exists()) {
                "Missing android/app/src/prod/google-services.json. Run tool/build_android_prod.sh (TAQ-499)."
            }
            val text = prodGoogleServices.readText()
            require(Regex("\"project_id\"\\s*:\\s*\"tashil-proptech-os\"").containsMatchIn(text)) {
                "android/app/src/prod/google-services.json is not the tashil-proptech-os config."
            }
            require(!text.contains("tashil-aqar-dev")) {
                "android/app/src/prod/google-services.json mentions the dev project."
            }
            require(text.contains("\"ae.tashilaqar.app\"")) {
                "android/app/src/prod/google-services.json has no client for ae.tashilaqar.app."
            }
        }
    }
}

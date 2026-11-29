plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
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
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.tashil_real_estate"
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

    // TAQ-252: `prod` keeps today's app (com.example.tashil_real_estate, app/google-services.json,
    // tashil-proptech-os). `dev` is a separate app id registered only in tashil-aqar-dev, with its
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

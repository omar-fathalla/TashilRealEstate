import com.android.build.api.dsl.ApplicationExtension
import java.io.FileInputStream
import java.util.Base64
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

// TAQ-499 (TAQ-507, TAQ-508): Play upload signing. android/key.properties (gitignored, never committed)
// names the upload keystore and its passwords: storeFile, storePassword, keyAlias, keyPassword. Only
// the prod flavor's release variant is signed with it; a prod release build refuses to run without a
// complete file, so a Play upload can never be signed with the debug key. Dev release builds keep the
// debug key, so updates over debug-signed dev installs and the dev App Links (debug SHA) keep working.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val requiredKeystoreKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingKeystoreKeys = requiredKeystoreKeys.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
val hasUploadKey = keystorePropertiesFile.exists() && missingKeystoreKeys.isEmpty()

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

    // TAQ-252 / TAQ-499: `prod` is the store app (ae.tashilaqar.app in tashil-proptech-os). Its config is
    // src/prod/google-services.json, not committed; tool/build_android_prod.sh fetches it.
    // `dev` is a separate app id registered only in tashil-aqar-dev, with its own
    // src/dev/google-services.json (not committed; tool/build_android_dev.sh fetches it).
    // pubspec.yaml keeps `default-flavor: prod`, so a build without --flavor builds the store app and
    // stops early unless the prod config, the PROD_FIREBASE_ANDROID_API_KEY define and (for a release)
    // android/key.properties are present (TAQ-509). Dev stays opt-in: a dev app id with prod Dart
    // options (FIREBASE_ENV defaults to prod) would be worse than a clear failure.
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
        // TAQ-507: applied to the prod release variant only (see androidComponents below).
        create("upload") {
            if (hasUploadKey) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Dev QA APKs (tool/build_android_dev.sh --release) keep the debug key, as before TAQ-499.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

androidComponents {
    // TAQ-507: only prodRelease is signed with the Play upload key.
    onVariants(selector().withBuildType("release").withFlavor("env" to "prod")) { variant ->
        if (hasUploadKey) {
            variant.signingConfig.setConfig(extensions.getByType(ApplicationExtension::class.java).signingConfigs.getByName("upload"))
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

// TAQ-252: a dev build must use the tashil-aqar-dev config. android/app/google-services.json is no
// longer tracked (TAQ-505), so without src/dev/google-services.json the google-services plugin would
// fail with a vague message; stop with a clear one instead.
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

// TAQ-499: a prod release (Play upload) must use the upload key and the ae.tashilaqar.app config, and
// every prod build needs the app's Android API key define (TAQ-509). Fail before any work starts.
gradle.taskGraph.whenReady {
    val own = allTasks.filter { it.project == project }
    if (own.any { it.name.contains("ProdRelease") }) {
        val storeFileName = keystoreProperties.getProperty("storeFile")
        when {
            !keystorePropertiesFile.exists() -> throw GradleException(
                "TAQ-499: a prod release needs android/key.properties (the Play upload keystore). " +
                    "Never sign a Play upload with the debug key.",
            )
            missingKeystoreKeys.isNotEmpty() -> throw GradleException(
                "TAQ-499: android/key.properties is missing or empty for: ${missingKeystoreKeys.joinToString()}. " +
                    "It needs storeFile, storePassword, keyAlias and keyPassword.",
            )
            !file(storeFileName).exists() -> throw GradleException(
                "TAQ-499: the keystore that storeFile in android/key.properties points to does not exist.",
            )
        }
    }
    if (own.any { it.name.startsWith("compileFlutterBuildProd") }) {
        val encodedDefines = (project.findProperty("dart-defines") as String?)?.split(",") ?: emptyList<String>()
        val defines: List<String> = encodedDefines.mapNotNull { encoded: String ->
            runCatching { Base64.getDecoder().decode(encoded).toString(Charsets.UTF_8) }.getOrNull()
        }
        if (defines.none { it.startsWith("PROD_FIREBASE_ANDROID_API_KEY=") && it.substringAfter("=").isNotBlank() }) {
            throw GradleException(
                "TAQ-499: a prod build needs --dart-define=PROD_FIREBASE_ANDROID_API_KEY (the ae.tashilaqar.app " +
                    "Android API key). Build with tool/build_android_prod.sh.",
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

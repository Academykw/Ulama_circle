import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
val configuredAdmobAppId = providers.gradleProperty("ADMOB_APP_ID").orNull
    ?: System.getenv("ADMOB_APP_ID")
val admobSampleAppId = "ca-app-pub-3940256099942544~3347511713"
android {
    namespace = "com.ulama.circle.lectures.ulama_circle"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.ulama.circle.lectures"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // A sample id keeps local/debug builds safe. Production ads remain
        // disabled in Dart until their ad-unit id is supplied as a dart-define.
        manifestPlaceholders["admobAppId"] =
            configuredAdmobAppId ?: admobSampleAppId
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

    buildTypes {
        release {
            // Sign release builds with the real keystore from key.properties.
            // Falls back to the debug key only if key.properties is absent (e.g.
            // a CI machine without the keystore), so the build never hard-fails.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // Minification is ON: Google Play flags apps whose DEX is below a
            // minimum obfuscated share ("DEX code optimisation is below our
            // threshold"). The keep rules in proguard-rules.pro protect the
            // reflection-based plugins (audio_service/media3, Firebase, Google
            // Sign-In) that R8 cannot see into.
            //
            // Resource shrinking stays OFF. It was the half of AGP 9's default
            // that broke the media notification ("You must specify an icon
            // resource id to build a CustomAction") — it strips audio_service's
            // notification-icon drawables, which are only referenced by string
            // name at runtime.
            isMinifyEnabled = true
            isShrinkResources = false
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

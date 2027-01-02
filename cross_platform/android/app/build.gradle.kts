import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Upload key for Google Play, read from android/key.properties (gitignored;
// a link to ~/.kumanda/key.properties on the release Mac). Without it, release
// builds fall back to the debug key so CI and fresh clones still build.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

// AdMob Android app "Kumanda" (an app ID is not a secret).
val admobAppId = (project.findProperty("kumandaAdmobAppId") as String?)
    ?: "ca-app-pub-3117486801133085~3472120260"

android {
    namespace = "com.ertugrul.lg_kumanda"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Play package name; permanent once published.
        applicationId = "com.ertugrul.kumanda"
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
        manifestPlaceholders["admobAppId"] = admobAppId
    }

    // Builds sent to the developer's own phones update themselves
    // (-PkumandaSelfUpdate=true, with --dart-define=KUMANDA_SELF_UPDATE=true).
    // Store builds must not hold the permission to install packages.
    if (project.hasProperty("kumandaSelfUpdate")) {
        sourceSets.getByName("release").manifest.srcFile("src/selfupdate/AndroidManifest.xml")
    }

    signingConfigs {
        if (keyProps.isNotEmpty()) {
            create("upload") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload") ?: signingConfigs.getByName("debug")
            proguardFiles("proguard-rules.pro")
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
    // The second-screen web view injects its script before page scripts run.
    implementation("androidx.webkit:webkit:1.14.0")
}

import java.util.Properties
import java.util.Base64

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProperties = Properties()
val signingFile = rootProject.file("key.properties")
if (signingFile.exists()) signingFile.inputStream().use { signingProperties.load(it) }
val dartDefines = (project.findProperty("dart-defines") as String? ?: "")
    .split(",").filter { it.isNotEmpty() }.mapNotNull {
        val decoded = String(Base64.getDecoder().decode(it)).split("=", limit = 2)
        if (decoded.size == 2) decoded[0] to decoded[1] else null
    }.toMap()

android {
    namespace = "top.teacherdesk.teacher_time_manager"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "top.teacherdesk.teacher_time_manager"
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
        // Native Firebase must be able to initialize after a cold background
        // start too. These are public app identifiers, never service-account keys.
        if (!dartDefines["TTM_FIREBASE_APP_ID"].isNullOrEmpty()) {
            resValue("string", "google_app_id", dartDefines.getValue("TTM_FIREBASE_APP_ID"))
            resValue("string", "google_api_key", dartDefines.getValue("TTM_FIREBASE_API_KEY"))
            resValue("string", "gcm_defaultSenderId", dartDefines.getValue("TTM_FIREBASE_SENDER_ID"))
            resValue("string", "project_id", dartDefines.getValue("TTM_FIREBASE_PROJECT_ID"))
        }
    }

    signingConfigs {
        if (signingFile.exists()) create("production") {
            storeFile = rootProject.file(signingProperties.getProperty("storeFile"))
            storePassword = signingProperties.getProperty("storePassword")
            keyAlias = signingProperties.getProperty("keyAlias")
            keyPassword = signingProperties.getProperty("keyPassword")
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("production")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

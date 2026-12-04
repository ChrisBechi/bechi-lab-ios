plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.bechiflix.bechi_player_prototype"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        val sourceLab = System.getenv("BECHI_SOURCE_LAB") == "1"
        applicationId = when {
            sourceLab -> "app.bechiflix.nativelab"
            System.getenv("BECHI_CODEC_TESTS") == "1" -> "app.bechiflix.codecchecks"
            else -> "app.bechiflix.codecdebug"
        }
        manifestPlaceholders["bechiAppLabel"] = if (sourceLab) "Bechi Flix" else "Bechi · Codecs"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseKey = System.getenv("BECHI_ANDROID_KEYSTORE_PATH")
    if (!releaseKey.isNullOrBlank()) {
        signingConfigs.create("persistentRelease") {
            storeFile = file(releaseKey)
            storePassword = System.getenv("BECHI_ANDROID_KEYSTORE_PASSWORD")
            keyAlias = "bechi-release"
            keyPassword = System.getenv("BECHI_ANDROID_KEYSTORE_PASSWORD")
        }
    }
    buildTypes {
        release {
            val productionApp = System.getenv("BECHI_SOURCE_LAB") == "1"
            if (productionApp && gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }) {
                require(!releaseKey.isNullOrBlank() && !System.getenv("BECHI_ANDROID_KEYSTORE_PASSWORD").isNullOrBlank()) {
                    "The Bechi Flix release requires its persistent signing key."
                }
            }
            signingConfig = if (productionApp && !releaseKey.isNullOrBlank()) signingConfigs.getByName("persistentRelease") else signingConfigs.getByName("debug")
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
    implementation("androidx.webkit:webkit:1.15.0")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-exoplayer-dash:1.11.1")
    implementation("androidx.media3:media3-ui:1.11.1")
    testImplementation("junit:junit:4.13.2")
}

import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = providers.environmentVariable("POLIPLAY_SIGNING_PROPERTIES")
    .orNull?.let { file(it) }
    ?: File(System.getProperty("user.home"), ".android/poliplay/signing.properties")
val upload = Properties().apply {
    if (signingFile.isFile) signingFile.inputStream().use { load(it) }
}

val uploadKey = signingFile.resolveSibling(upload.getProperty("storeFile", "missing-upload-key"))
val signingReady = uploadKey.isFile && listOf("storeFile", "storePassword", "keyAlias")
    .all { !upload.getProperty(it).isNullOrBlank() }

val checkUploadKey = tasks.register("checkUploadKey") {
    doLast {
        check(signingReady) {
            "Release signing requires a valid ~/.android/poliplay/signing.properties or POLIPLAY_SIGNING_PROPERTIES."
        }
    }
}
tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(checkUploadKey)
}

android {
    namespace = "io.github.milesnegrete.poliplay"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.milesnegrete.poliplay"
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
    }

    signingConfigs {
        create("upload") {
            // An absent key must fail release signing, never fall back to debug.
            storeFile = uploadKey
            storePassword = upload.getProperty("storePassword")
            keyAlias = upload.getProperty("keyAlias")
            keyPassword = upload.getProperty("keyPassword", storePassword)
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("upload")
        }
    }
}

// Keep existing development installs and their private data accessible.
androidComponents {
    onVariants(selector().withBuildType("profile")) { variant ->
        variant.applicationId.set("io.github.milesnegrete.poliplay.profile")
    }
    onVariants(selector().withBuildType("debug")) { variant ->
        variant.applicationId.set("com.example.poliplay")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-session:1.11.1")
}

flutter {
    source = "../.."
}

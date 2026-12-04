import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release credentials come from a caller-supplied file outside the checkout.
val releaseSigningPath = providers.environmentVariable("ORBIT_SIGNING_PROPERTIES").orNull
val checkoutPath = rootProject.projectDir.parentFile.canonicalFile.toPath()
val releaseSigningFile = releaseSigningPath?.let { file(it).canonicalFile }
val releaseSigning = releaseSigningFile?.let { source ->
    require(source.isFile) { "ORBIT_SIGNING_PROPERTIES must point to a readable properties file" }
    require(!source.toPath().startsWith(checkoutPath)) { "Keep release signing properties outside the checkout" }
    Properties().apply { source.inputStream().use(::load) }
}
fun Properties.signingValue(name: String): String =
    getProperty(name)?.takeIf(String::isNotBlank) ?: error("Release signing field is missing: $name")

android {
    namespace = "app.orbit"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        // Needed for the audit build's app_name override (off by default in AGP 9).
        resValues = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.orbit"
        // Android 8.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (releaseSigning != null && releaseSigningFile != null) {
        val releaseKey = signingConfigs.create("orbitRelease") {
            val keystore = releaseSigningFile.parentFile.resolve(releaseSigning.signingValue("storeFile")).canonicalFile
            require(!keystore.toPath().startsWith(checkoutPath)) { "Keep the release keystore outside the checkout" }
            storeFile = keystore
            storePassword = releaseSigning.signingValue("storePassword")
            keyAlias = releaseSigning.signingValue("keyAlias")
            keyPassword = releaseSigning.signingValue("keyPassword")
        }
        buildTypes.getByName("release") { signingConfig = releaseKey }
    }

    // The isolated debug package can coexist with a normal installation.
    if (providers.gradleProperty("orbit.isolatedAudit").orNull == "true") {
        buildTypes.getByName("debug") {
            applicationIdSuffix = ".audit"
            resValue("string", "app_name", "Orbit Audit")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(releaseSigning != null) { "Set ORBIT_SIGNING_PROPERTIES to build a signed release APK" }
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

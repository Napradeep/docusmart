import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import com.android.build.api.dsl.LibraryExtension

group = "com.docusmart.ocr"
version = "1.0.0"

plugins {
    id("com.android.library")
}

val agpMajor = com.android.Version.ANDROID_GRADLE_PLUGIN_VERSION.substringBefore('.').toInt()
if (agpMajor < 9) {
    pluginManager.apply("org.jetbrains.kotlin.android")
}

repositories {
    google()
    mavenCentral()
    // Tesseract4Android is published on JitPack only.
    maven {
        url = uri("https://jitpack.io")
        content { includeGroup("cz.adaptech.tesseract4android") }
    }
}

configure<LibraryExtension> {
    namespace = "com.docusmart.ocr"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        // Keep rules that apps using this plugin need for release (R8) builds.
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

plugins.withId("org.jetbrains.kotlin.android") {
    extensions.configure<org.jetbrains.kotlin.gradle.dsl.KotlinAndroidProjectExtension> {
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_17)
        }
    }
}

dependencies {
    // Latin-script model bundled in the APK: works offline from first use.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
}

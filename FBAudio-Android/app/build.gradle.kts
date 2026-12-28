import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.dagger.hilt.android")
    id("com.google.devtools.ksp")
    id("org.jetbrains.kotlin.plugin.serialization")
}

val generateSharedData by tasks.registering(GenerateSharedData::class) {
    sharedDataDir = rootProject.file("../fbaudio-shared")
    outputDir = file("${project.buildDir}/generated/shared")
    assetsDir = file("${project.buildDir}/generated/shared-assets")
}

val fbaLocalProps = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}

android {
    namespace = "com.dharmachakra.fba_android"
    compileSdk = 36
    buildToolsVersion = "36.0.0"

    defaultConfig {
        applicationId = "com.dharmachakra.fba_android"
        minSdk = 26
        targetSdk = 36
        versionCode = 19
        versionName = "0.13.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // FBA v2 API client key (per the API owners: identifies the app, not a secret).
        buildConfigField("String", "FBA_CLIENT_KEY", "\"${fbaLocalProps.getProperty("FBA_CLIENT_KEY", "")}\"")
    }

    signingConfigs {
        create("release") {
            val localProps = rootProject.file("local.properties")
            val props = Properties()
            if (localProps.exists()) props.load(FileInputStream(localProps))
            storeFile = file(props.getProperty("RELEASE_STORE_FILE", "../fbaudio-release.keystore"))
            storePassword = props.getProperty("RELEASE_STORE_PASSWORD", "")
            keyAlias = props.getProperty("RELEASE_KEY_ALIAS", "fbaudio")
            keyPassword = props.getProperty("RELEASE_KEY_PASSWORD", "")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = signingConfigs.getByName("release")
            // Remote crash reporting is debug-only; keep release builds tokenless.
            buildConfigField("String", "CRASH_REPORT_TG_TOKEN", "\"\"")
            buildConfigField("String", "CRASH_REPORT_TG_CHAT", "\"\"")
        }
        debug {
            // Debug-only remote crash reporting to the developer's own Telegram
            // chat. Values come from the build environment — empty (disabled)
            // unless TELEGRAM_BOT_TOKEN/TELEGRAM_USER_ID are set at build time.
            // NEVER publish an APK built with these set.
            buildConfigField("String", "CRASH_REPORT_TG_TOKEN", "\"${System.getenv("TELEGRAM_BOT_TOKEN") ?: ""}\"")
            buildConfigField("String", "CRASH_REPORT_TG_CHAT", "\"${System.getenv("TELEGRAM_USER_ID") ?: ""}\"")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    composeOptions {
        kotlinCompilerExtensionVersion = "1.5.14"
    }

    sourceSets["main"].java.srcDir("${project.buildDir}/generated/shared")
    sourceSets["main"].res.srcDir("${project.buildDir}/generated/shared-res")
    sourceSets["main"].assets.srcDir("${project.buildDir}/generated/shared-assets")
}

tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
    dependsOn(generateSharedData)
}
// The generated images and assets are merged by tasks that don't wait for Kotlin.
tasks.named("preBuild") { dependsOn(generateSharedData) }

dependencies {
    // Compose BOM
    val composeBom = platform("androidx.compose:compose-bom:2024.09.00")
    implementation(composeBom)
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material:material-icons-extended")
    debugImplementation("androidx.compose.ui:ui-tooling")

    // Core
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.activity:activity-compose:1.9.3")

    // Navigation
    implementation("androidx.navigation:navigation-compose:2.8.4")
    implementation("androidx.hilt:hilt-navigation-compose:1.2.0")

    // Hilt
    implementation("com.google.dagger:hilt-android:2.50")
    ksp("com.google.dagger:hilt-compiler:2.50")

    // Room
    implementation("androidx.room:room-runtime:2.6.1")
    implementation("androidx.room:room-ktx:2.6.1")
    ksp("androidx.room:room-compiler:2.6.1")

    // Media3 (ExoPlayer)
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-session:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")

    // Network / Parsing
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("com.squareup.okhttp3:logging-interceptor:4.12.0")
    implementation("org.jsoup:jsoup:1.17.2")
    implementation("androidx.browser:browser:1.8.0")
    implementation("com.google.code.gson:gson:2.10.1")
    // Generated FBA v2 API client (app/src/main/java/.../api) uses kotlinx.serialization.
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.6.3")

    // Image loading
    implementation("io.coil-kt:coil-compose:2.5.0")
    // Full-screen player colours from the artwork
    implementation("androidx.palette:palette-ktx:1.0.0")

    // Testing
    testImplementation("junit:junit:4.13.2")
    // On-device tests (./gradlew connectedDebugAndroidTest with a phone attached):
    // exercise the media browse tree the way Android Auto does.
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")

    // Google Play's in-app update, for the "Please update the app" screen
    implementation("com.google.android.play:app-update:2.1.0")

    // WorkManager
    implementation("androidx.work:work-runtime-ktx:2.10.0")
    implementation("androidx.hilt:hilt-work:1.2.0")
    ksp("androidx.hilt:hilt-compiler:1.2.0")
}

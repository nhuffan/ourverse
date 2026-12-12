import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// Local Supabase connection (never committed): written by scripts/local-config.sh into local.properties.
// Only the URL and publishable (anon) key are ever exposed to the client — never a service-role key.
val localProps = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}
fun clientConfig(name: String): String = localProps.getProperty(name) ?: providers.gradleProperty(name).orNull ?: ""

// Upload-key signing for store builds. keystore.properties is git-ignored; CI can pass the same
// values as ORV_* environment variables. Without them, release builds are produced unsigned.
val keystoreProps = Properties().apply {
    rootProject.file("keystore.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}
fun signingValue(name: String, env: String): String? =
    keystoreProps.getProperty(name) ?: providers.environmentVariable(env).orNull
val releaseStoreFile = signingValue("storeFile", "ORV_KEYSTORE_FILE")

android {
    namespace = "app.ourverse.android"
    // Compose BOM 2026.12 requires compileSdk >= 37.1 (minor API level). targetSdk stays 36.
    compileSdk {
        version = release(libs.versions.android.compileSdk.get().toInt()) {
            minorApiLevel = libs.versions.android.compileSdkMinor.get().toInt()
        }
    }

    defaultConfig {
        applicationId = "com.ourverse.app"
        minSdk = libs.versions.android.minSdk.get().toInt()
        targetSdk = libs.versions.android.targetSdk.get().toInt()
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField("String", "SUPABASE_URL", "\"${clientConfig("supabase.url")}\"")
        buildConfigField("String", "SUPABASE_PUBLISHABLE_KEY", "\"${clientConfig("supabase.publishableKey")}\"")
    }

    signingConfigs {
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFile)
                storePassword = signingValue("storePassword", "ORV_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ORV_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ORV_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfigs.findByName("release")?.let { signingConfig = it }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    // Vietnamese is the default (values/), English is values-en/.
    androidResources { localeFilters += listOf("vi", "en") }
}

dependencies {
    implementation(project(":shared"))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.glance.appwidget)
    implementation(libs.glance.material3)
    implementation(libs.work.runtime)
    implementation(libs.coil.compose)
    implementation(libs.coil.network)
    implementation(libs.exifinterface)
    debugImplementation(libs.compose.ui.tooling)
    debugImplementation(libs.compose.ui.test.manifest)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.runner)
}

// Store bundles must point at a hosted HTTPS backend. assembleRelease without config stays allowed
// (CI checks that R8 succeeds), but never with a local/cleartext URL.
val releaseBackendUrl = clientConfig("supabase.url")
tasks.matching { it.name == "assembleRelease" || it.name == "bundleRelease" }.configureEach {
    // Copy into locals so the action does not capture the script object (configuration cache).
    val taskName = name
    val url = releaseBackendUrl
    doFirst {
        val ok = url.startsWith("https://") || (url.isBlank() && taskName == "assembleRelease")
        check(ok) { "$taskName needs supabase.url=https://… (scripts/local-config.sh --remote); got '$url'" }
    }
}

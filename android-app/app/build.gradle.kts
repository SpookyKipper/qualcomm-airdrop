import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Optional local release signing: if android-app/keystore.properties exists, release is
// signed with that key instead of the debug key.
//
// CI does NOT use this path. The shipped release APK is post-quantum hybrid (APK Signature
// Scheme v3.2: ECDSA P-384 + ML-DSA-65), which AGP cannot emit at all, so the workflow
// re-signs the Gradle output with apksigner - see scripts/build/sign_apk_hybrid.sh and
// docs/SIGNING.md. Anything set here is discarded by that re-sign.
val keystorePropsFile = rootProject.file("keystore.properties")
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) keystorePropsFile.inputStream().use { load(it) }
}

// The APK ships inside the module zip, so its version is the module's package version:
// poco-f8-pro-airdrop/module.prop is the single source of truth for both fields. Hardcoding
// them here is how the app ended up advertising 1.9.0 inside a 2.0.9 module.
val modulePropFile = rootProject.file("../poco-f8-pro-airdrop/module.prop")
require(modulePropFile.isFile) {
    "missing ${modulePropFile.path}: the app version is derived from the module package"
}
val moduleProp = Properties().apply { modulePropFile.inputStream().use { load(it) } }
val appVersionName = requireNotNull(moduleProp.getProperty("version")?.trim()) {
    "${modulePropFile.path} has no 'version=' line"
}
val appVersionCode = requireNotNull(moduleProp.getProperty("versionCode")?.trim()?.toIntOrNull()) {
    "${modulePropFile.path} has no integer 'versionCode=' line"
}

android {
    namespace = "com.spookysrv.annibale_airdrop"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.spookysrv.annibale_airdrop"
        minSdk = 31
        targetSdk = 35
        versionCode = appVersionCode
        versionName = appVersionName

        vectorDrawables {
            useSupportLibrary = true
        }
    }

    signingConfigs {
        if (keystoreProps.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = if (keystoreProps.getProperty("storeFile") != null) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")

    debugImplementation("androidx.compose.ui:ui-tooling")
}

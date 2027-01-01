plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "app.mirroring.connector"
    compileSdk = 36

    defaultConfig {
        // The Mac app looks for this ID (ConnectorClient.package), so change both together.
        applicationId = "app.mirroring.connector"
        minSdk = 26
        targetSdk = 36
        versionCode = 310
        versionName = "3.1"
    }

    signingConfigs {
        // A shared test key, so that any copy of this project can update any other. Its password is public:
        // set CONNECTOR_KEYSTORE and the other variables to sign what you publish with a key of your own.
        create("connector") {
            val own = System.getenv("CONNECTOR_KEYSTORE")
            storeFile = if (own != null) file(own) else rootProject.file("signing/preview.jks")
            storePassword = if (own != null) System.getenv("CONNECTOR_STORE_PASSWORD") else "preview"
            keyAlias = if (own != null) System.getenv("CONNECTOR_KEY_ALIAS") else "preview"
            keyPassword = if (own != null) System.getenv("CONNECTOR_KEY_PASSWORD") else "preview"
        }
    }

    buildTypes {
        debug { signingConfig = signingConfigs.getByName("connector") }
        release {
            signingConfig = signingConfigs.getByName("connector")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11) }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}

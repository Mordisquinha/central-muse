plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "ai.letsjoin.centralmuse"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        applicationId = "ai.letsjoin.centralmuse"
        minSdk = 29
        targetSdk = 36
        versionCode = (findProperty("codigo") as String?)?.toInt() ?: 2
        versionName = findProperty("versao") as String? ?: "1.1"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    // A mesma ponte.js do app de Mac.
    sourceSets["main"].assets.directories.add("../../compartilhado")

    val chave = rootProject.file("../assinatura/central-muse.keystore")
    signingConfigs {
        if (chave.exists()) create("pessoal") {
            storeFile = chave
            storePassword = rootProject.file("../assinatura/central-muse.senha").readText().trim()
            keyAlias = "central-muse"
            keyPassword = storePassword
        }
    }
    buildTypes {
        debug { applicationIdSuffix = ".ensaio" }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("pessoal")
        }
    }
    buildFeatures { compose = true }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.webkit:webkit:1.18.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test:core-ktx:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
}

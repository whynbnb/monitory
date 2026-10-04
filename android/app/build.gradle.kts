plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "me.whynbnb.monitory"
    // Dhizuku-API 2.6.0 要求 compileSdk >= 37
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "me.whynbnb.monitory"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Rust 内核编译产物（.so）由 scripts/build_rust.sh 输出到此目录
    sourceSets["main"].jniLibs.srcDirs("src/main/jniLibs")
    sourceSets["main"].java.srcDirs("src/main/kotlin")

    packaging {
        jniLibs {
            // 保持 .so 解压到文件系统，便于 dlopen 与调试
            useLegacyPackaging = false
        }
        resources {
            excludes += setOf("META-INF/*.kotlin_module")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = false
            isShrinkResources = false
        }
        debug {
            isMinifyEnabled = false
        }
    }

    lint {
        abortOnError = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

configurations.all {
    // Shizuku 的 AAR 依赖 androidx.annotation 等，避免版本冲突
    resolutionStrategy {
        force("androidx.annotation:annotation:1.9.1")
    }
}

dependencies {
    // Shizuku：免 root 调用系统 API / shell
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
    // Dhizuku：Device Owner 级能力
    implementation("io.github.iamr0s:Dhizuku-API:2.6.0")
}

flutter {
    source = "../.."
}

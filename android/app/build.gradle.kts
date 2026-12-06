import java.io.File
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val projectKeystorePropertiesFile = rootProject.file("key.properties")
val externalSigningDir = File(
    System.getenv("DEEPCHAT_SIGNING_DIR")
        ?: File(System.getProperty("user.home"), ".deepchat-signing").path,
)
val externalKeystorePropertiesFile = File(externalSigningDir, "key.properties")
val keystorePropertiesFile = when {
    projectKeystorePropertiesFile.exists() -> projectKeystorePropertiesFile
    externalKeystorePropertiesFile.exists() -> externalKeystorePropertiesFile
    else -> projectKeystorePropertiesFile
}
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val resolveStoreFile: (String) -> File = { raw ->
    val candidate = File(raw)
    when {
        candidate.isAbsolute -> candidate
        keystorePropertiesFile == projectKeystorePropertiesFile -> file(raw)
        else -> File(externalSigningDir, raw)
    }
}

android {
    namespace = "ai.deepchat.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ai.deepchat.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = resolveStoreFile(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Никакого fallback на debug-подпись: она общеизвестна и
            // позволяет подделывать обновления. Если ключа нет, сборка
            // release завершится ошибкой (см. taskGraph ниже), а debug
            // продолжит работать.
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    lint {
        // Lint из AGP падает на разборе JavaDoc в этом окружении.
        // Статический анализ делаем через `flutter analyze` и тесты.
        checkReleaseBuilds = false
        abortOnError = false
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

// Без release-keystore нельзя собирать release-вариант, иначе можно
// случайно опубликовать APK с публичной debug-подписью. Проверка выполняется
// только при запуске release-задачи, чтобы не ломать debug/CI-сборки.
gradle.taskGraph.whenReady {
    val releaseRequested = allTasks.any { task ->
        task.name == "assembleRelease" || task.name == "bundleRelease"
    }
    if (releaseRequested && !keystorePropertiesFile.exists()) {
        throw GradleException(
            "Release signing is not configured. Create android/key.properties " +
                "and android/app/release.jks, or put key.properties/release.jks " +
                "into DEEPCHAT_SIGNING_DIR (default: ~/.deepchat-signing)."
        )
    }
}

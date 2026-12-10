plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

android {
    namespace = "com.zaya.app.zaya"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.zaya.app.zaya"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // AdMob : identifiant de test de Google tant que le compte éditeur n'est pas validé (régie v1 §13).
        manifestPlaceholders["admobAppId"] =
            (project.findProperty("admobAppId") as String?) ?: "ca-app-pub-3940256099942544~3347511713"
    }

    // Audit bêta : on exclut les libs natives x86/x86_64 (émulateurs seulement, ~25 Mo de poids mort sur tout
    // téléphone réel). `ndk.abiFilters` ne suffit pas ici : avec `flutter build apk --target-platform android-arm64`,
    // le greffon Flutter ignore ce filtre pour les .so des plugins (WebRTC/LiveKit, ML Kit), qui restaient embarqués
    // pour toutes les ABI. L'exclusion à l'empaquetage (jniLibs) agit en fin de chaîne et n'est pas contournée.
    // armeabi-v7a est conservé (décision zaya-app-95, téléphones 32 bits), mais n'est RÉELLEMENT exécutable que si le
    // build produit aussi le moteur Flutter v7a (`--target-platform android-arm,android-arm64`). Pour un App Bundle
    // Play Store, retirer ces exclusions : le Play Store livre déjà la bonne ABI par appareil.
    packaging {
        jniLibs {
            excludes += listOf("**/x86/**", "**/x86_64/**")
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // The app's custom FCM service references FirebaseMessagingService directly; the Flutter plugin's
    // implementation dependency is not exported to this app module.
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-messaging")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

import java.io.DataInputStream
import java.io.IOException
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing material is deliberately optional: without it the release
// build still succeeds but produces an UNSIGNED package, so the task stays
// usable for someone who only wants to inspect the build. What must never
// happen is a release silently signed with the public debug key, so the
// expected certificate is pinned in CI as RELEASE_SIGNER_SHA256 instead.
//
// Local builds read android/keystore.properties, which is git-ignored and kept
// outside version control. CI supplies the same four values as environment
// variables. See docs/release-signing.md.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("keystore.properties")
    if (file.isFile) file.inputStream().use { load(it) }
}

fun signingValue(key: String, vararg environmentNames: String): String? =
    keystoreProperties.getProperty(key)?.takeIf { it.isNotBlank() }
        ?: environmentNames.firstNotNullOfOrNull { name ->
            System.getenv(name)?.takeIf { it.isNotBlank() }
        }

val releaseStoreFile = signingValue("storeFile", "RELEASE_KEYSTORE_FILE")
val releaseStorePassword = signingValue("storePassword", "RELEASE_STORE_PASSWORD")
val releaseKeyAlias = signingValue("keyAlias", "RELEASE_KEY_ALIAS")
val releaseKeyPassword = signingValue("keyPassword", "RELEASE_KEY_PASSWORD")
val hasReleaseSigning = listOf(
    releaseStoreFile,
    releaseStorePassword,
    releaseKeyAlias,
    releaseKeyPassword,
).all { it != null }

// A different application ID keeps a local modified build's data separate.
val coexistBuild = providers.environmentVariable("FQAPP_COEXIST")
    .map { it.toBoolean() }
    .getOrElse(false)

android {
    namespace = "com.fqapp.fqapp"
    compileSdk = flutter.compileSdkVersion
    // Compile the in-repository crypto core with the NDK's 16 KiB support.
    ndkVersion = "28.2.13676358"

    externalNativeBuild {
        cmake {
            path = file("../../native/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = if (coexistBuild) "com.fqapp.fqapp.mod" else "com.fqapp.fqapp"
        manifestPlaceholders["appLabel"] = if (coexistBuild) "阅读·改" else "阅读"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // No ndk.abiFilters here on purpose: `flutter build apk
        // --split-per-abi` makes the Flutter Gradle plugin configure AGP
        // splits, and AGP rejects abiFilters whenever splits are set
        // ("abiFilters cannot be present when splits abi filters are set").
        // The split APKs therefore contain exactly the ABIs Flutter was
        // asked to build (--target-platform android-arm,android-arm64).
        // scripts/verify_android_apk.py --abi rejects any unexpected ABI in
        // the APK. Always build with the documented split command; a plain fat
        // `flutter build apk` would include an unnecessary x86_64 slice.
        //
        // NOTE: do not re-add abiFilters to "restrict" the build. It breaks
        // every split build at configuration time.
        externalNativeBuild {
            cmake {
                // shortplay_tempo 是 issue #129 的 WSOLA 时伸缩库，必须一起打包；
                // 漏在这里 Gradle 不会编译它，运行期 System.loadLibrary 会抛
                // UnsatisfiedLinkError。
                targets += listOf("shortplay_crypto", "shortplay_tempo")
            }
        }
    }

    // 安装期解包原生库。**别删这个开关**：AGP 对 minSdk >= 23 默认把 .so 以
    // 不压缩方式直接映射，APK 会因此变大 10.6 MiB（v1.0.208 实测 32.95 MiB，
    // 打开后 19.9 MiB），下载与 sideload 成本全落在用户身上。它原本是为
    // issue #466 的 bytevc2 转码器（需要 exec 磁盘上的真实文件）加的，转码器
    // 已随联网栈一起删除，但「压缩存放」本身仍然是这个包想要的形态。
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
        // BouncyCastle 是 `com.hierynomus:smbj` 的传递依赖，它的 Picnic 后量子签名
        // 方案会附带三份查找表（lowmcL1/L3/L5.bin.properties），打进 APK 后压缩体积
        // 约 1.19 MB —— 本项目只用 SMB3 同步所需的 AES-CCM/CMAC（bcprov），从不
        // 实例化 Picnic，因此这些表是纯死重。`shrinkResources` 只处理 Android 资源，
        // 管不到 jar 内的 Java 资源，必须在这里显式排除。
        resources {
            excludes += "org/bouncycastle/pqc/**"
        }
    }

    signingConfigs {
        getByName("debug") {
            // CI supplies an absolute path instead of relying on the runner's
            // Android user-directory defaults for debug.keystore.
            providers.environmentVariable("FQAPP_DEBUG_KEYSTORE").orNull?.let { keystorePath ->
                storeFile = file(keystorePath)
            }
        }
        if (hasReleaseSigning) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFile!!)
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
                // minSdk is 24, so V2 alone installs on every supported device;
                // V1 stays enabled because some OEM installers on Android 7
                // still verify it.
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    buildTypes {
        debug {
            // Opt-in local runs may coexist with an installed release whose
            // signing certificate cannot be replaced by the debug key.
            val debugSuffix = providers.gradleProperty("fqappDebugApplicationIdSuffix")
                .orElse(providers.environmentVariable("FQAPP_DEBUG_APPLICATION_ID_SUFFIX"))
                .orNull
            if (debugSuffix == ".debug") {
                applicationIdSuffix = ".debug"
            }
        }
        release {
            // The release APK carries its own signing identity. Debug builds
            // keep the debug key so `flutter run` and overwrite-installing a
            // local test build keep working. A package signed by the older test
            // key cannot be overwritten by these -- it must be uninstalled.
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("commons-net:commons-net:3.12.0")
    implementation("com.hierynomus:smbj:0.14.0")
    implementation("org.glassfish:javax.el:3.0.1-b12")

    // OkHttp powers HttpBridge.httpRange, the range fetcher the C crypto
    // core calls back into for streaming CENC decrypt.
    implementation("com.squareup.okhttp3:okhttp:4.12.0")

    // Media3 ExoPlayer — NativePlayerPlugin host for short-drama playback.
    val media3Version = "1.4.1"
    implementation("androidx.media3:media3-exoplayer:$media3Version")
    implementation("androidx.media3:media3-common:$media3Version")
    implementation("androidx.media3:media3-datasource:$media3Version")

    // MediaStyle + MediaSessionCompat for the listen-mode foreground notification.
    // Without a media session the notification is a plain one: on Android 12+ its
    // action buttons stay hidden until the user expands it, and the app never shows
    // up in the system media controls (Quick Settings card, lock screen, headset keys).
    implementation("androidx.media:media:1.7.0")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.mockito:mockito-core:5.23.0")
}

flutter {
    source = "../.."
}

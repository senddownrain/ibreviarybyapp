import java.io.FileInputStream
import java.util.Properties
import java.util.Base64
import com.google.gms.googleservices.GoogleServicesTask
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.interfaces.RSAPublicKey
import java.security.cert.X509Certificate
import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

/**
 * Upload key for Google Play (never in Git). Read from the environment
 * (CI: ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS,
 * ANDROID_KEY_PASSWORD) or from android/key.properties (local Mac:
 * storeFile, storePassword, keyAlias, keyPassword). See docs/RELEASE_BETA.md.
 */
val uploadKey: Map<String, String>? = run {
    val env = System.getenv()
    if (!env["ANDROID_KEYSTORE_PATH"].isNullOrBlank()) {
        mapOf(
            "storeFile" to env.getValue("ANDROID_KEYSTORE_PATH"),
            "storePassword" to env["ANDROID_KEYSTORE_PASSWORD"].orEmpty(),
            "keyAlias" to env["ANDROID_KEY_ALIAS"].orEmpty(),
            "keyPassword" to env["ANDROID_KEY_PASSWORD"].orEmpty(),
        )
    } else {
        val file = rootProject.file("key.properties")
        if (!file.exists()) {
            null
        } else {
            val properties = Properties().apply { FileInputStream(file).use { load(it) } }
            properties.stringPropertyNames().associateWith { properties.getProperty(it) }
        }
    }
}

// Select a synthetic native configuration before FirebaseInitProvider runs.
// Selecting task inputs also invalidates Gradle's cache on the next normal build.
val dartDefines = (project.findProperty("dart-defines") as? String)
    .orEmpty().split(",").mapNotNull {
        runCatching { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }.getOrNull()
    }
val useFirebaseEmulators = "PRIEST_USE_EMULATORS=true" in dartDefines

// Keep the default variant/output paths used by Fastlane, Codemagic and CI.
// The production build command opts into the named store flavors.
val useStoreFlavors = System.getenv("MYBREV_ANDROID_STORE_FLAVORS") == "1"
val testLabOnly = System.getenv("MYBREV_TEST_LAB_ONLY") == "1"
if (testLabOnly) {
    check(useStoreFlavors && "MYBREV_DEV_MOBILE=true" in dartDefines) {
        "Test Lab requires the DEV playtest flavor."
    }
}
if ("MYBREV_DEV_MOBILE=true" in dartDefines) {
    check(useStoreFlavors && !useFirebaseEmulators) { "DEV requires the playtest flavor without emulators." }
}
val productionKeystore = providers.environmentVariable("PROD_ANDROID_KEYSTORE_PATH")
val productionStorePassword = providers.environmentVariable("PROD_ANDROID_KEYSTORE_PASSWORD")
val productionAlias = providers.environmentVariable("PROD_ANDROID_KEY_ALIAS")
val productionKeyPassword = providers.environmentVariable("PROD_ANDROID_KEY_PASSWORD")
val productionFirebase = file(
    System.getenv("PROD_ANDROID_FIREBASE_JSON")?.takeIf { it.isNotBlank() }
        ?: "src/production/google-services.json",
)
val productionFirebaseAppId = "1:344097781816:android:0abc7ca8ffe10c33fd8ecd"
val productionUploadSha256 = "29DA49911FAEC031ADFC22F057512694E79CECFDC5F64B6A99AC138916261D6E"
val productionSourceSha = System.getenv("MYBREV_RELEASE_SHA").orEmpty()
val productionV1Root = "https://malitounik.by/content-release/v1/"
val productionTransport = if ("MYBREV_MOBILE_TRANSPORT=release-v1" in dartDefines) "release-v1" else "legacy"

afterEvaluate {
    if (useStoreFlavors && !useFirebaseEmulators) {
        tasks.withType<GoogleServicesTask>().matching { it.name.startsWith("processPlaytest") }.configureEach {
            val devConfig = rootProject.file("../.dev-config/google-services.json")
            googleServicesJsonFiles.set(listOf(devConfig))
            doFirst {
                val config = JsonSlurper().parse(devConfig) as Map<*, *>
                val info = config["project_info"] as Map<*, *>
                val client = (config["client"] as List<*>).filterIsInstance<Map<*, *>>()
                    .map { it["client_info"] as Map<*, *> }.single {
                        (it["android_client_info"] as Map<*, *>)["package_name"] == "by.mybrev.playtest2026"
                    }
                check(info["project_id"] == "malitounik-dev" && info["project_number"] == "1014733316034" &&
                    client["mobilesdk_app_id"] == "1:1014733316034:android:e3d82eafa4759b2a2ec05b")
                for (expected in listOf("MYBREV_DEV_MOBILE=true", "MYBREV_MOBILE_TRANSPORT=release-v1",
                    "CONTENT_DELIVERY_MODE=release-v1", "CONTENT_RELEASE_V1_ROOT=https://malitounik-dev.web.app/content-release/v1/")) {
                    check(dartDefines.filter { it.substringBefore("=") == expected.substringBefore("=") } == listOf(expected))
                }
            }
        }
    }
    if (useFirebaseEmulators) {
        val debugVariant = if (useStoreFlavors) "PlaytestDebug" else "Debug"
        tasks.named<GoogleServicesTask>("process${debugVariant}GoogleServices") {
            googleServicesJsonFiles.set(listOf(file("src/firebaseEmulator/google-services.json")))
        }
    }
    if (useStoreFlavors && !testLabOnly) {
        val verifyProduction = tasks.register("verifyProductionReleaseInputs") {
            doLast {
                check(productionSourceSha.matches(Regex("[0-9a-f]{40}"))) {
                    "Production requires a full approved source SHA. Use the mobile production build command."
                }
                check(project.findProperty("target")?.toString()?.replace('\\', '/')
                    ?.let { it == "lib/main.dart" || it == rootProject.file("../lib/main.dart").invariantSeparatorsPath } == true
                ) { "Production must build lib/main.dart using the mobile production build command." }
                val expectedTransportDefines = if (productionTransport == "release-v1") {
                    listOf("MYBREV_MOBILE_TRANSPORT=release-v1", "CONTENT_DELIVERY_MODE=release-v1",
                        "CONTENT_RELEASE_V1_ROOT=$productionV1Root")
                } else {
                    listOf("MYBREV_MOBILE_TRANSPORT=legacy")
                }
                check(dartDefines.filterNot { it.startsWith("FLUTTER_") }.sorted() ==
                    expectedTransportDefines.sorted() &&
                    "FLUTTER_APP_FLAVOR=production" in dartDefines
                ) { "Production requires an approved content transport without QA Dart defines." }
                check(flutter.versionName.matches(Regex("[1-9][0-9]*\\.[0-9]+\\.[0-9]+")) &&
                    flutter.versionCode in 72..2_100_000_000
                ) { "Production requires an explicit --build-name and --build-number (72 or higher)." }
                val credentials = listOf(productionKeystore, productionStorePassword, productionAlias, productionKeyPassword)
                val values = credentials.map { it.orNull }
                check(values.all { !it.isNullOrBlank() }) {
                    "Production Android signing requires PROD_ANDROID_KEYSTORE_PATH, PROD_ANDROID_KEYSTORE_PASSWORD, PROD_ANDROID_KEY_ALIAS and PROD_ANDROID_KEY_PASSWORD."
                }
                val (path, storePassword, alias, keyPassword) = values.filterNotNull()
                val keystore = file(path)
                check(keystore.isFile) { "Production Android keystore is missing." }
                val certificate = try {
                    val store = KeyStore.getInstance(keystore, storePassword.toCharArray())
                    check(store.getKey(alias, keyPassword.toCharArray()) is PrivateKey)
                    (store.getCertificate(alias) as X509Certificate).apply { checkValidity() }
                } catch (_: Exception) {
                    error("Production keystore must contain an accessible private key and a valid certificate for the configured alias.")
                }
                val rsa = certificate.publicKey as? RSAPublicKey
                check(rsa != null && rsa.modulus.bitLength() >= 2048) {
                    "Production Android signing requires an RSA certificate of at least 2048 bits."
                }
                val digest = MessageDigest.getInstance("SHA-256").digest(certificate.encoded)
                    .joinToString("") { "%02X".format(it) }
                check(digest == productionUploadSha256) {
                    "Production upload certificate SHA-256 differs from the approved Google Play upload certificate."
                }
                check(productionFirebase.isFile) { "Place the production Firebase JSON in android/app/src/production/google-services.json." }
                val config = JsonSlurper().parse(productionFirebase) as Map<*, *>
                val firebaseProject = config["project_info"] as? Map<*, *>
                val clients = (config["client"] as? List<*>)?.filterIsInstance<Map<*, *>>().orEmpty()
                val client = clients.mapNotNull { it["client_info"] as? Map<*, *> }.singleOrNull {
                    (it["android_client_info"] as? Map<*, *>)?.get("package_name") == "com.prayerbook.app"
                }
                check(firebaseProject?.get("project_id") == "ibreviaryby" &&
                    firebaseProject["project_number"] == "344097781816" &&
                    client?.get("mobilesdk_app_id") == productionFirebaseAppId
                ) { "Production Firebase JSON must include the approved com.prayerbook.app registration." }
            }
        }
        tasks.named("preProductionReleaseBuild") { dependsOn(verifyProduction) }
        tasks.named<GoogleServicesTask>("processProductionReleaseGoogleServices") {
            googleServicesJsonFiles.set(listOf(productionFirebase))
            dependsOn(verifyProduction)
        }
        // AGP registers this task only when a signing configuration has credentials.
        tasks.matching { it.name == "validateSigningProductionRelease" }.configureEach {
            dependsOn(verifyProduction)
        }
    }
}

android {
    if (useFirebaseEmulators) {
        sourceSets.getByName("debug").manifest.srcFile("src/firebaseEmulator/AndroidManifest.xml")
    }
    // Code namespace (R, BuildConfig, MainActivity); independent of the
    // store identity below and not visible to Google Play.
    namespace = "com.example.mybrev_flutter"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Temporary Google Play test identity «MyBrev Test». Bound to the
        // Play Console app after the first upload: never rename it.
        applicationId = "by.mybrev.playtest2026"
        manifestPlaceholders["appLabel"] = "MyBrev Test"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (uploadKey != null) {
            create("upload") {
                storeFile = file(uploadKey.getValue("storeFile"))
                storePassword = uploadKey["storePassword"]
                keyAlias = uploadKey["keyAlias"]
                keyPassword = uploadKey["keyPassword"]
            }
        }
        if (useStoreFlavors) {
            create("productionUpload") {
                storeFile = productionKeystore.orNull?.takeIf { it.isNotBlank() }?.let { file(it) }
                storePassword = productionStorePassword.orNull
                keyAlias = productionAlias.orNull
                keyPassword = productionKeyPassword.orNull
            }
        }
    }

    val testSigning = signingConfigs.findByName("upload") ?: signingConfigs.getByName("debug")
    if (useStoreFlavors) {
        flavorDimensions += "store"
        productFlavors {
            create("playtest") {
                dimension = "store"
                signingConfig = testSigning
            }
            create("production") {
                dimension = "store"
                applicationId = "com.prayerbook.app"
                manifestPlaceholders["appLabel"] = "@string/production_app_name"
                manifestPlaceholders["releaseSourceSha"] = productionSourceSha
                manifestPlaceholders["releaseContentTransport"] = productionTransport
                manifestPlaceholders["releaseContentRoot"] = if (productionTransport == "release-v1") productionV1Root else "none"
                signingConfig = signingConfigs.getByName("productionUpload")
            }
        }
    }

    buildTypes {
        release {
            // Without an upload key (a developer Mac without key.properties,
            // the Codemagic debug workflow) a release build is debug-signed so
            // `flutter run --release` works; such a bundle is refused by the
            // release lane (fastlane android) and by Google Play.
            if (!useStoreFlavors) signingConfig = testSigning
        }
    }
}

androidComponents {
    if (useStoreFlavors) {
        beforeVariants(selector().withFlavor("store" to "production")) {
            it.enable = !testLabOnly && it.buildType == "release"
        }
    }
}

flutter {
    source = "../.."
}

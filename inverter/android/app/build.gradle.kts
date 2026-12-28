import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The app and the box have one version number, it stands in the box's program.
val version = Regex("VERSION = \"(.*?)\"").find(file("../../EcoInverter/EcoInverter.ino").readText())!!.groupValues[1]
val key: String? = System.getenv("ECOSAFAR_STORE_FILE")

android {
    namespace = "pk.ecosafar.inverter"
    compileSdk = 36
    defaultConfig {
        applicationId = "pk.ecosafar.inverter"
        minSdk = 24
        targetSdk = 36
        versionCode = System.getenv("BUILD_NUMBER")?.toInt() ?: 1
        versionName = version
    }
    signingConfigs {
        if (key != null) create("ecosafar") {
            storeFile = file(key)
            storePassword = System.getenv("ECOSAFAR_STORE_PASSWORD")
            storeType = "pkcs12"
            keyAlias = "ecosafar"
            keyPassword = System.getenv("ECOSAFAR_STORE_PASSWORD")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.getByName(if (key != null) "ecosafar" else "debug")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions.unitTests {
        isIncludeAndroidResources = true
        all { it.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2") }  // see settings.gradle.kts
    }
    lint {
        warningsAsErrors = true
        disable += listOf("GradleDependency", "AndroidGradlePluginVersion", "OldTargetApi", "NewerVersionAvailable")
    }
}

kotlin.compilerOptions {
    jvmTarget = JvmTarget.JVM_17
    allWarningsAsErrors = true
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16")
}

// The page and the box's program are put into assets/ by build.py and pack.py.
tasks.named("preBuild") {
    val assets = file("src/main/assets")
    doFirst {
        for (f in listOf("index.html", "esp32.bin", "esp32-start.bin", "esp32s3.bin", "esp32s3-start.bin", "firmware.txt")) if (!File(assets, f).exists()) throw GradleException("$f is missing, see inverter/android/README.md")
    }
}

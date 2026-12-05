import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// Địa chỉ server gắn sẵn vào app (giống CHOTLIVE_SERVER_URL của bản iPhone).
// Lấy theo thứ tự: -PchotliveServerUrl=..., biến môi trường CHOTLIVE_SERVER_URL,
// dòng chotliveServerUrl=... trong android/local.properties (không đưa lên git).
// Không có ở đâu cả = không gắn sẵn, màn đăng nhập cho nhập địa chỉ server bằng tay.
// Không ghi địa chỉ thật vào file này: nó nằm trên git và lộ ra cho ai đọc được repo.
val localProps = Properties().apply {
    val f = rootProject.file("local.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val serverUrl: String = ((project.findProperty("chotliveServerUrl") as String?)
    ?: System.getenv("CHOTLIVE_SERVER_URL")
    ?: localProps.getProperty("chotliveServerUrl")
    ?: "").trim().trimEnd('/')

// Số bản dựng (versionCode) tăng theo số commit để bản mới cài đè được bản cũ.
// Có thể đặt thẳng bằng -PbuildNumber=... hoặc biến môi trường CHOTLIVE_BUILD_NUMBER.
// Không đếm đúng được (không có git, hoặc bản clone nông chỉ có vài commit): bản debug vẫn build,
// bản release dừng build (xem kiểm tra ở cuối file) vì số nhỏ hơn bản cũ thì không cài đè được.
fun git(vararg args: String): String? = try {
    val p = ProcessBuilder("git", *args).directory(rootDir).redirectErrorStream(true).start()
    val out = p.inputStream.bufferedReader().readText().trim()
    if (p.waitFor() == 0) out else null
} catch (e: Exception) { null }

val buildNumberOverride: String? = ((project.findProperty("buildNumber") as String?)
    ?: System.getenv("CHOTLIVE_BUILD_NUMBER"))?.trim()?.takeIf { it.isNotEmpty() }
val commitCount: Int? = git("rev-list", "--count", "HEAD")?.toIntOrNull()?.takeIf { it > 0 }
val buildNumberProblem: String? = when {
    buildNumberOverride != null ->
        if (buildNumberOverride.toIntOrNull()?.takeIf { it > 0 } == null) "Số bản dựng \"$buildNumberOverride\" không phải số nguyên dương." else null
    commitCount == null ->
        "Không đếm được số commit (thiếu git hoặc thư mục không phải repo git). Cài git hoặc truyền -PbuildNumber=..."
    git("rev-parse", "--is-shallow-repository") == "true" ->
        "Bản clone nông (shallow): đếm được $commitCount commit, ít hơn thật. Chạy \"git fetch --unshallow\" hoặc truyền -PbuildNumber=..."
    else -> null
}
val buildNumber: Int = buildNumberOverride?.toIntOrNull()?.takeIf { it > 0 } ?: commitCount ?: 1

val keystoreProps = Properties().apply {
    val f = rootProject.file("keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val keystoreKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val keystoreProblem: String? = when {
    keystoreProps.isEmpty -> "Thiếu android/keystore.properties: bản release sẽ bị ký bằng khoá debug, không cài đè được lên app đang dùng."
    keystoreKeys.any { keystoreProps.getProperty(it).isNullOrBlank() } ->
        "android/keystore.properties thiếu dòng: " + keystoreKeys.filter { keystoreProps.getProperty(it).isNullOrBlank() }.joinToString(", ")
    !rootProject.file(keystoreProps.getProperty("storeFile")).exists() ->
        "Không thấy file khoá ${keystoreProps.getProperty("storeFile")} (ghi trong android/keystore.properties)."
    else -> null
}
// Chỉ để thử build release trên máy không có khoá (APK ra KHÔNG được gửi cho khách).
val allowDebugSigning = (project.findProperty("allowDebugSigning") as String?) == "true"

android {
    namespace = "com.chotlive.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.chotlive.app"
        minSdk = 26
        targetSdk = 35
        versionCode = buildNumber
        versionName = "1.0.$buildNumber"
        buildConfigField("String", "SERVER_URL", "\"$serverUrl\"")
    }

    signingConfigs {
        create("release") {
            if (keystoreProblem == null) {
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
                storeType = keystoreProps.getProperty("storeType", "pkcs12")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = if (keystoreProblem == null) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    testOptions {
        // Store dùng Handler của Android; trong test JVM các lớp Android trả giá trị mặc định thay vì báo lỗi.
        unitTests.isReturnDefaultValues = true
    }
    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
    packaging {
        resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}", "DebugProbesKt.bin")
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.10.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")

    testImplementation("junit:junit:4.13.2")
}

// Bản release phải ký bằng khoá thật và có số bản dựng đúng, nếu không bản mới không cài đè được lên app
// đang dùng (khách phải gỡ app). Dừng ngay khi bắt đầu build thay vì lặng lẽ ra APK hỏng.
// Chỉ kiểm tra khi thật sự đóng gói bản release: build debug và chạy test không cần khoá.
gradle.taskGraph.whenReady {
    val releasing = allTasks.any { it.project == project && it.name in setOf("packageRelease", "signReleaseBundle") }
    if (!releasing) return@whenReady
    val problems = listOfNotNull(
        buildNumberProblem,
        keystoreProblem?.takeUnless { allowDebugSigning },
    )
    if (problems.isNotEmpty()) {
        throw GradleException("Không build bản release được:\n- " + problems.joinToString("\n- ") +
            "\nXem android/README.md, mục Build APK.")
    }
    if (keystoreProblem != null) logger.warn("CẢNH BÁO: bản release này ký bằng khoá debug (-PallowDebugSigning=true), không gửi cho khách.")
}

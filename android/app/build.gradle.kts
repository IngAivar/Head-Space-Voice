import java.awt.RenderingHints
import java.awt.image.BufferedImage
import javax.imageio.ImageIO
plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ru.headspace.headspace_voice"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ru.headspace.headspace_voice"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Sign the unsigned release APK externally with apksigner.
            signingConfig = null
            proguardFiles("proguard-rules.pro")
        }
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


// Regenerate launcher resources from the original artwork with :app:launcherIcons.
tasks.register("launcherIcons") {
    val source = file("../../assets/launcher.png")
    val res = file("src/main/res")
    doLast {
        val artwork = ImageIO.read(source)
        fun render(path: String, size: Int, crop: Int) {
            val bitmap = BufferedImage(size, size, BufferedImage.TYPE_INT_RGB)
            val g = bitmap.createGraphics()
            g.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_BICUBIC)
            val start = (artwork.width - crop) / 2
            g.drawImage(artwork, 0, 0, size, size, start, start, start + crop, start + crop, null)
            g.dispose()
            val output = res.resolve(path)
            output.parentFile.mkdirs()
            ImageIO.write(bitmap, "png", output)
        }
        mapOf("mdpi" to 48, "hdpi" to 72, "xhdpi" to 96, "xxhdpi" to 144, "xxxhdpi" to 192)
            .forEach { (density, size) -> render("mipmap-$density/ic_launcher.png", size, 728) }
        // Android masks the central 72 dp of the 108 dp foreground.
        render("drawable-nodpi/launcher_art.png", 432, 1024)
    }
}

dependencies {
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
    testImplementation("junit:junit:4.13.2")
}

// Compile the offline decoders for every ABI in the universal APK.
val rustRoot = rootProject.file("../native")
val cargoOut = rootProject.file("../build/native")
val nativeOut = layout.buildDirectory.dir("generated/hsvJni")
val host = System.getProperty("os.name").lowercase()
val toolchain = when {
    host.contains("windows") -> "windows-x86_64"
    host.contains("mac") -> "darwin-x86_64"
    else -> "linux-x86_64"
}
val ndkBin = android.sdkDirectory.resolve("ndk/"+android.ndkVersion+"/toolchains/llvm/prebuilt/$toolchain/bin")
android.sourceSets.getByName("main").jniLibs.srcDir(nativeOut.get().asFile)
val decoders = tasks.register<Sync>("pageDecoders") {
    into(nativeOut)
}
for ((abi, target) in mapOf("arm64-v8a" to "aarch64-linux-android",
    "armeabi-v7a" to "armv7-linux-androideabi", "x86_64" to "x86_64-linux-android")) {
    val lib = cargoOut.resolve("$target/release/libhsv_pages.so")
    val compile = tasks.register<Exec>("cargo_$abi") {
        workingDir(rustRoot)
        inputs.files(rustRoot.resolve("Cargo.lock"), rustRoot.resolve("Cargo.toml"), rustRoot.resolve("src"))
        outputs.file(lib)
        val clang = target.replace("armv7-", "armv7a-") + "24-clang" + if (host.contains("windows")) ".cmd" else ""
        environment("CARGO_TARGET_" + target.uppercase().replace('-', '_') + "_LINKER", ndkBin.resolve(clang).absolutePath)
        environment("CARGO_TARGET_DIR", cargoOut.absolutePath)
        environment("RUSTFLAGS", "-C link-arg=-Wl,-z,max-page-size=16384")
        commandLine("cargo", "build", "--release", "--locked", "--target", target)
    }
    decoders.configure {
        dependsOn(compile)
        from(lib) { into(abi) }
    }
}
tasks.named("preBuild") { dependsOn(decoders) }

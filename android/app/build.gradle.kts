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
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

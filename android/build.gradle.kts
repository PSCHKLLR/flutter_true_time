buildscript {
    repositories { google(); mavenCentral() }
    dependencies {
        classpath("com.android.tools.build:gradle:" + (project.findProperty("flutterTrueTimeAgpVersion") ?: "8.11.1"))
    }
}
plugins { id("com.android.library") }
group = "dev.pschkllr.flutter_true_time"
allprojects { repositories { google(); mavenCentral() } }
extensions.configure<com.android.build.api.dsl.LibraryExtension> {
    namespace = "dev.pschkllr.flutter_true_time"
    compileSdk = 36
    defaultConfig { minSdk = 24 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

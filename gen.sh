#!/bin/bash
# TWO CLIENT v0.2 - generates the Android project. Run by CI before the Gradle build.
set -e
mkdir -p app/src/main/java/com/twoclient/app app/src/main/res/drawable
cat > settings.gradle.kts <<'EOF'
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "TwoClient"
include(":app")
EOF
cat > build.gradle.kts <<'EOF'
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "2.0.20" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.20" apply false
}
EOF
cat > gradle.properties <<'EOF'
android.useAndroidX=true
org.gradle.jvmargs=-Xmx3g
kotlin.code.style=official
EOF
cat > app/build.gradle.kts <<'EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "com.twoclient.app"
    compileSdk = 34
    defaultConfig {
        applicationId = "com.twoclient.app"
        minSdk = 26
        targetSdk = 34
        versionCode = 2
        versionName = "0.2.0"
    }sed -i 's/var tab by mutableIntStateOf(0)/var tab by remember { mutableIntStateOf(0) }/' app/src/main/java/com/twoclient/app/MainActivity.kt
grep -n "var tab" app/src/main/java/com/twoclient/app/MainActivity.kt

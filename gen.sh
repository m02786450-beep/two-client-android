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
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.09.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.core:core-ktx:1.13.1")
}
EOF
cat > app/src/main/AndroidManifest.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <queries>
        <package android:name="com.mojang.minecraftpe" />
    </queries>
    <application
        android:label="TWO CLIENT"
        android:icon="@drawable/ic_launcher"
        android:supportsRtl="true"
        android:theme="@android:style/Theme.Material.NoActionBar">
        <activity android:name=".MainActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
        <service
            android:name=".HudService"
            android:exported="false"
            android:foregroundServiceType="specialUse">
            <property
                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Floating HUD overlay shown over the game" />
        </service>
    </application>
</manifest>
EOF
cat > app/src/main/res/drawable/ic_launcher.xml <<'EOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="96dp" android:height="96dp"
    android:viewportWidth="48" android:viewportHeight="48">
    <path android:fillColor="#05080A" android:pathData="M0,0h48v48h-48z" />
    <path android:fillColor="#0D1316" android:strokeColor="#18E0F5" android:strokeWidth="2"
        android:pathData="M24,8L38,16L38,32L24,40L10,32L10,16Z" />
    <path android:strokeColor="#18E0F5" android:strokeWidth="2"
        android:pathData="M10,16L24,24L38,16M24,24L24,40" />
</vector>
EOF
cat > app/src/main/java/com/twoclient/app/HudService.kt <<'EOF'
package com.twoclient.app
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
class Prefs(c: Context) {
    private val sp = c.getSharedPreferences("two", Context.MODE_PRIVATE)
    fun b(k: String, d: Boolean = true) = sp.getBoolean(k, d)
    fun setB(k: String, v: Boolean) = sp.edit().putBoolean(k, v).apply()
    fun f(k: String, d: Float) = sp.getFloat(k, d)
    fun setF(k: String, v: Float) = sp.edit().putFloat(k, v).apply()
    fun i(k: String, d: Int) = sp.getInt(k, d)
    fun setI(k: String, v: Int) = sp.edit().putInt(k, v).apply()
    fun clear() = sp.edit().clear().apply()
}
class HudService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var tv: TextView? = null
    private var wm: WindowManager? = null
    private val tick = object : Runnable {
        override fun run() {
            update()
            handler.postDelayed(this, 1000)
        }
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() {
        super.onCreate()
        running = true
        sessionStart = SystemClock.elapsedRealtime()
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startFg()
        if (tv == null) show()
        return START_STICKY
    }
    private fun startFg() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("hud", "HUD overlay", NotificationManager.IMPORTANCE_MIN))
        val n = Notification.Builder(this, "hud")
            .setContentTitle("TWO CLIENT HUD is on")
            .setContentText("Open TWO CLIENT to turn it off")
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1, n)
        }
    }
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun show() {
        val p = Prefs(this)
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val view = TextView(this)
        view.setTextColor(Color.WHITE)
        view.typeface = Typeface.MONOSPACE
        view.setPadding(dp(12), dp(7), dp(12), dp(7))
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        )
        lp.gravity = Gravity.TOP or Gravity.START
        lp.x = p.i("hud_x", dp(12))
        lp.y = p.i("hud_y", dp(24))
        var sx = 0f
        var sy = 0f
        var ox = 0
        var oy = 0
        view.setOnTouchListener { _, e ->
            if (e.action == MotionEvent.ACTION_DOWN) {
                sx = e.rawX
                sy = e.rawY
                ox = lp.x
                oy = lp.y
            } else if (e.action == MotionEvent.ACTION_MOVE) {
                lp.x = ox + (e.rawX - sx).toInt()
                lp.y = oy + (e.rawY - sy).toInt()
                wm?.updateViewLayout(view, lp)
            } else if (e.action == MotionEvent.ACTION_UP) {
                p.setI("hud_x", lp.x)
                p.setI("hud_y", lp.y)
            }
            true
        }
        tv = view
        view.alpha = 0f
        wm?.addView(view, lp)
        view.animate().alpha(1f).setDuration(300).start()
        update()
        handler.postDelayed(tick, 1000)
    }
    private fun update() {
        val view = tv ?: return
        val p = Prefs(this)
        val scale = p.f("scale", 1f)
        val a = (p.f("opacity", 0.85f) * 255).toInt()
        view.textSize = 13f * scale
        val bg = GradientDrawable()
        bg.setColor(Color.argb(a, 5, 8, 10))
        bg.cornerRadius = dp(10).toFloat()
        bg.setStroke(dp(1), Color.argb(130, 24, 224, 245))
        view.background = bg
        view.text = buildText(this)
    }
    override fun onDestroy() {
        handler.removeCallbacks(tick)
        tv?.let { wm?.removeView(it) }
        tv = null
        running = false
        super.onDestroy()
    }
    companion object {
        @Volatile var running = false
        var sessionStart = SystemClock.elapsedRealtime()
        fun buildText(ctx: Context): String {
            val p = Prefs(ctx)
            val parts = mutableListOf<String>()
            if (p.b("w_brand")) parts.add("TWO CLIENT")
            if (p.b("w_clock")) parts.add(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date()))
            if (p.b("w_session")) {
                val s = (SystemClock.elapsedRealtime() - sessionStart) / 1000
                parts.add(String.format(Locale.US, "%02d:%02d", s / 60, s % 60))
            }
            if (p.b("w_battery")) {
                val i = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                val lvl = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                val sc = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                if (lvl >= 0) parts.add("BAT " + (lvl * 100 / sc) + "%")
            }
            if (p.b("w_ram", false)) {
                val mi = ActivityManager.MemoryInfo()
                (ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mi)
                parts.add("RAM " + (mi.availMem / 1048576) + "MB free")
            }
            return if (parts.isEmpty()) "HUD (no widgets on)" else parts.joinToString("  |  ")
        }
    }
}
EOF
cat > app/src/main/java/com/twoclient/app/MainActivity.kt <<'EOF'
package com.twoclient.app
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import kotlinx.coroutines.delay
const val MC = "com.mojang.minecraftpe"
val Cyan = Color(0xFF18E0F5)
val Panel = Color(0xFF0D1316)
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { App() }
    }
}
fun toast(c: Context, m: String) = Toast.makeText(c, m, Toast.LENGTH_LONG).show()
fun mcVersion(c: Context): String? = try {
    c.packageManager.getPackageInfo(MC, 0).versionName
} catch (e: Exception) {
    null
}
@Composable
fun App() {
    var tab by remember { mutableIntStateOf(0) }
    val names = listOf("Home", "HUD", "Modules", "Info")
    val glyphs = listOf("H", "U", "M", "i")
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Cyan,
            onPrimary = Color(0xFF001318),
            background = Color(0xFF05080A),
            surface = Panel,
            onBackground = Color.White,
            onSurface = Color.White,
            surfaceVariant = Color(0xFF141C20)
        )
    ) {
        Scaffold(
            containerColor = Color(0xFF05080A),
            bottomBar = {
                NavigationBar(containerColor = Color(0xFF080D10)) {
                    names.forEachIndexed { i, n ->
                        NavigationBarItem(
                            selected = tab == i,
                            onClick = { tab = i },
                            icon = { Text(glyphs[i], fontWeight = FontWeight.Bold) },
                            label = { Text(n) }
                        )
                    }
                }
            }
        ) { pad ->
            Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp)) {
                when (tab) {
                    0 -> Home()
                    1 -> HudTab()
                    2 -> Modules()
                    else -> Info()
                }
            }
        }
    }
}
@Composable
fun Box2(content: @Composable () -> Unit) {
    Card(
        modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp),
        colors = CardDefaults.cardColors(containerColor = Panel),
        border = BorderStroke(1.dp, Color(0x4418E0F5))
    ) {
        Column(Modifier.padding(14.dp)) { content() }
    }
}
@Composable
fun Home() {
    val ctx = LocalContext.current
    var running by remember { mutableStateOf(HudService.running) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) importPack(ctx, uri)
    }
    Text("TWO CLIENT", fontSize = 28.sp, fontWeight = FontWeight.ExtraBold, color = Cyan)
    Text("v0.2.0 - companion + overlay HUD", color = Color.Gray)
    Spacer(Modifier.height(16.dp))
    val v = mcVersion(ctx)
    Box2 {
        Text("Minecraft Bedrock: " + (if (v != null) "installed ($v)" else "not found on this phone"))
        Text("Overlay permission: " + (if (Settings.canDrawOverlays(ctx)) "granted" else "not granted"))
        Text("HUD overlay: " + (if (running) "ON" else "OFF"))
    }
    Button(
        onClick = {
            val i = ctx.packageManager.getLaunchIntentForPackage(MC)
            if (i == null) toast(ctx, "Minecraft Bedrock is not installed") else ctx.startActivity(i)
        },
        modifier = Modifier.fillMaxWidth().height(56.dp)
    ) { Text("Launch Minecraft", fontSize = 17.sp, fontWeight = FontWeight.Bold) }
    Spacer(Modifier.height(10.dp))
    if (!running) {
        OutlinedButton(
            onClick = {
                if (!Settings.canDrawOverlays(ctx)) {
                    ctx.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + ctx.packageName)))
                    toast(ctx, "Allow 'Display over other apps', then press Start HUD again")
                } else {
                    ContextCompat.startForegroundService(ctx, Intent(ctx, HudService::class.java))
                    running = true
                }
            },
            modifier = Modifier.fillMaxWidth().height(52.dp)
        ) { Text("Start HUD overlay") }
    } else {
        OutlinedButton(
            onClick = {
                ctx.stopService(Intent(ctx, HudService::class.java))
                running = false
            },
            modifier = Modifier.fillMaxWidth().height(52.dp)
        ) { Text("Stop HUD overlay") }
    }
    Spacer(Modifier.height(10.dp))
    OutlinedButton(
        onClick = { picker.launch(arrayOf("*/*")) },
        modifier = Modifier.fillMaxWidth().height(52.dp)
    ) { Text("Import .mcpack / .mcaddon into Minecraft") }
    Spacer(Modifier.height(10.dp))
    Text(
        "Start the HUD, then open Minecraft. Drag the HUD with your finger to move it. It shows phone data only, not game data.",
        color = Color.Gray,
        fontSize = 13.sp
    )
}
fun importPack(ctx: Context, uri: Uri) {
    val i = Intent(Intent.ACTION_VIEW)
    i.setDataAndType(uri, "application/octet-stream")
    i.setPackage(MC)
    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    try {
        ctx.startActivity(i)
    } catch (e: ActivityNotFoundException) {
        toast(ctx, "Minecraft could not open this file (is it installed, and is it a .mcpack?)")
    } catch (e: Exception) {
        toast(ctx, "Could not hand the file to Minecraft")
    }
}
@Composable
fun SwitchRow(title: String, sub: String, key: String, def: Boolean = true) {
    val p = Prefs(LocalContext.current)
    var on by remember { mutableStateOf(p.b(key, def)) }
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text(sub, color = Color.Gray, fontSize = 12.sp)
        }
        Switch(checked = on, onCheckedChange = {
            on = it
            p.setB(key, it)
        })
    }
}
@Composable
fun HudTab() {
    val ctx = LocalContext.current
    val p = Prefs(ctx)
    var preview by remember { mutableStateOf(HudService.buildText(ctx)) }
    LaunchedEffect(Unit) {
        while (true) {
            preview = HudService.buildText(ctx)
            delay(1000)
        }
    }
    var scale by remember { mutableFloatStateOf(p.f("scale", 1f)) }
    var op by remember { mutableFloatStateOf(p.f("opacity", 0.85f)) }
    Text("HUD", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Text("Preview (the overlay looks like this)", color = Color.Gray, fontSize = 12.sp)
    Box2 { Text(preview, fontFamily = FontFamily.Monospace, color = Cyan) }
    Box2 {
        SwitchRow("Brand tag", "TWO CLIENT label", "w_brand")
        SwitchRow("Clock", "Phone time", "w_clock")
        SwitchRow("Session timer", "Time since the HUD started", "w_session")
        SwitchRow("Battery", "Phone battery level", "w_battery")
        SwitchRow("Free RAM", "Phone memory available", "w_ram", false)
    }
    Box2 {
        Text("Size")
        Slider(value = scale, onValueChange = {
            scale = it
            p.setF("scale", it)
        }, valueRange = 0.8f..1.8f)
        Text("Opacity")
        Slider(value = op, onValueChange = {
            op = it
            p.setF("opacity", it)
        }, valueRange = 0.3f..1f)
    }
    Text(
        "Not available: Minecraft FPS, ping, coordinates, armor, potions, health. Android does not let one app read another app's game data. Those need a Minecraft behavior pack, which is not built yet.",
        color = Color.Gray,
        fontSize = 13.sp
    )
}
@Composable
fun ModRow(name: String, status: String, note: String) {
    Column(Modifier.padding(vertical = 6.dp)) {
        Row {
            Text(name, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Text(status, color = if (status == "Working") Cyan else Color(0xFFFF8A8A), fontSize = 12.sp)
        }
        Text(note, color = Color.Gray, fontSize = 12.sp)
    }
}
@Composable
fun Modules() {
    Text("Modules", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Text("Honest status of each feature in this version", color = Color.Gray, fontSize = 12.sp)
    Spacer(Modifier.height(8.dp))
    Box2 {
        ModRow("Clock, session, battery, RAM HUD", "Working", "Native overlay. Switch them on the HUD tab.")
        ModRow("Draggable HUD position", "Working", "Drag the overlay; position is saved.")
        ModRow("Launch Minecraft", "Working", "Opens the installed Bedrock app.")
        ModRow("Import resource packs", "Partly", "Hands the file to Minecraft; depends on the Minecraft version.")
        ModRow("Custom crosshair / fullbright look", "Not built", "Possible with a resource pack. Planned.")
        ModRow("Coordinates, armor, potions HUD", "Not built", "Needs a behavior pack with the Script API. Planned.")
        ModRow("Minecraft FPS and ping", "Unsupported", "Android does not expose another app's FPS or network.")
        ModRow("Zoom, Freelook", "Unsupported", "Needs code inside the game, not possible on Android.")
        ModRow("Servers, profiles, backups", "Not built", "Planned for the next version.")
    }
}
@Composable
fun Info() {
    val ctx = LocalContext.current
    Text("Diagnostics", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Spacer(Modifier.height(8.dp))
    Box2 {
        Text("App version: 0.2.0")
        Text("Android: " + Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + ")")
        Text("Device: " + Build.MANUFACTURER + " " + Build.MODEL)
        Text("Minecraft: " + (mcVersion(ctx) ?: "not installed"))
        Text("Overlay permission: " + (if (Settings.canDrawOverlays(ctx)) "granted" else "not granted"))
        Text("HUD running: " + HudService.running)
    }
    OutlinedButton(
        onClick = {
            Prefs(ctx).clear()
            toast(ctx, "Settings reset")
        },
        modifier = Modifier.fillMaxWidth().height(52.dp)
    ) { Text("Reset all settings") }
    Spacer(Modifier.height(10.dp))
    Text(
        "TWO CLIENT does not modify Minecraft and cannot read its memory. The HUD is a separate floating window.",
        color = Color.Gray,
        fontSize = 13.sp
    )
}
EOF
echo "TWO CLIENT project generated"

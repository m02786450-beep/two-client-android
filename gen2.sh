#!/bin/bash
# TWO CLIENT v0.3 - overwrites the app sources with the Figma-style HUD and new tools
set -e
sed -i 's/versionCode = 2/versionCode = 3/; s/0.2.0/0.3.0/' app/build.gradle.kts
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
import android.os.PowerManager
import android.os.SystemClock
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
val THEMES = listOf(
    "Cyan" to 0xFF18E0F5L,
    "Purple" to 0xFFB06CFFL,
    "Red" to 0xFFFF4D5AL,
    "White" to 0xFFFFFFFFL
)
fun accentOf(i: Int): Long = THEMES[i.coerceIn(0, THEMES.size - 1)].second
class Prefs(c: Context) {
    private val sp = c.getSharedPreferences("two", Context.MODE_PRIVATE)
    fun b(k: String, d: Boolean = true) = sp.getBoolean(k, d)
    fun setB(k: String, v: Boolean) = sp.edit().putBoolean(k, v).apply()
    fun f(k: String, d: Float) = sp.getFloat(k, d)
    fun setF(k: String, v: Float) = sp.edit().putFloat(k, v).apply()
    fun i(k: String, d: Int) = sp.getInt(k, d)
    fun setI(k: String, v: Int) = sp.edit().putInt(k, v).apply()
    fun s(k: String, d: String): String = sp.getString(k, d) ?: d
    fun setS(k: String, v: String) = sp.edit().putString(k, v).apply()
    fun list(k: String): List<String> {
        val a = JSONArray(s(k, "[]"))
        return List(a.length()) { a.getString(it) }
    }
    fun setList(k: String, l: List<String>) = setS(k, JSONArray(l).toString())
    fun clear() = sp.edit().clear().apply()
    fun snapshot(): JSONObject {
        val o = JSONObject()
        for ((k, v) in sp.all) {
            if (k.startsWith("w_") || k == "scale" || k == "opacity" || k == "theme") o.put(k, v)
        }
        return o
    }
    fun applySnapshot(o: JSONObject) {
        val e = sp.edit()
        for (k in o.keys()) {
            if (k.startsWith("w_")) e.putBoolean(k, o.getBoolean(k))
            else if (k == "theme") e.putInt(k, o.getInt(k))
            else if (k == "scale" || k == "opacity") e.putFloat(k, o.getDouble(k).toFloat())
        }
        e.apply()
    }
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
        view.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        view.setPadding(dp(10), dp(6), dp(10), dp(6))
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        )
        if (Build.VERSION.SDK_INT >= 31) {
            lp.flags = lp.flags or WindowManager.LayoutParams.FLAG_BLUR_BEHIND
            lp.blurBehindRadius = dp(17)
        }
        val right = p.b("w_right", false)
        lp.gravity = if (right) (Gravity.TOP or Gravity.END) else (Gravity.TOP or Gravity.START)
        val sgn = if (right) -1 else 1
        lp.x = p.i("hud_x", dp(10))
        lp.y = p.i("hud_y", dp(20))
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
                lp.x = ox + sgn * (e.rawX - sx).toInt()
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
        val a = (p.f("opacity", 0.4f) * 255).toInt()
        val accent = accentOf(p.i("theme", 0)).toInt()
        view.textSize = 15f * scale
        val bg = GradientDrawable()
        bg.setColor(Color.argb(a, 0, 0, 0))
        bg.cornerRadius = dp(4).toFloat()
        bg.setStroke(dp(1), Color.argb(40, 255, 255, 255))
        view.background = bg
        val parts = buildParts(this)
        val ssb = SpannableStringBuilder()
        parts.forEachIndexed { i, s ->
            if (i > 0) {
                val st0 = ssb.length
                ssb.append("  |  ")
                ssb.setSpan(ForegroundColorSpan(Color.argb(110, 255, 255, 255)), st0, ssb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            val st = ssb.length
            ssb.append(s)
            if (i == 0 && p.b("w_brand")) {
                ssb.setSpan(ForegroundColorSpan(accent), st, ssb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            if (s == "HOT") {
                ssb.setSpan(ForegroundColorSpan(Color.rgb(255, 90, 90)), st, ssb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
        if (parts.isEmpty()) ssb.append("HUD (no widgets on)")
        view.text = ssb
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
        fun buildParts(ctx: Context): List<String> {
            val p = Prefs(ctx)
            val parts = mutableListOf<String>()
            val bi = ctx.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            if (p.b("w_brand")) parts.add("TWO CLIENT")
            if (p.b("w_clock")) parts.add(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date()))
            if (p.b("w_session")) {
                val s = (SystemClock.elapsedRealtime() - sessionStart) / 1000
                parts.add(String.format(Locale.US, "%02d:%02d", s / 60, s % 60))
            }
            if (p.b("w_battery")) {
                val lvl = bi?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                val sc = bi?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                if (lvl >= 0) parts.add("BAT " + (lvl * 100 / sc) + "%")
            }
            if (p.b("w_temp", false)) {
                val t = bi?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
                if (t > 0) parts.add(String.format(Locale.US, "%.1f C", t / 10.0))
            }
            if (p.b("w_ram", false)) {
                val mi = ActivityManager.MemoryInfo()
                (ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mi)
                parts.add("RAM " + (mi.availMem / 1048576) + "MB free")
            }
            if (p.b("w_thermal", true) && Build.VERSION.SDK_INT >= 29) {
                val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
                if (pm.currentThermalStatus >= PowerManager.THERMAL_STATUS_MODERATE) parts.add("HOT")
            }
            return parts
        }
        fun buildText(ctx: Context): String {
            val l = buildParts(ctx)
            return if (l.isEmpty()) "HUD (no widgets on)" else l.joinToString("  |  ")
        }
    }
}
EOF
cat > app/src/main/java/com/twoclient/app/Catalog.kt <<'EOF'
package com.twoclient.app
const val CATALOG = """
HUD|FPS counter|U|Needs data from inside the game
HUD|Ping counter|U|Needs data from inside the game
HUD|CPS counter|U|Touches in the game cannot be seen by another app
HUD|Coordinates|P|Possible with a behavior pack (Script API)
HUD|Armor HUD|P|Possible with a behavior pack
HUD|Potion HUD|P|Possible with a behavior pack
HUD|Health and hunger|P|Possible with a behavior pack
HUD|Keystrokes|U|Game touches cannot be read
HUD|Clock|W|Phone clock in the overlay
HUD|Session timer|W|Time since the HUD started
HUD|Server display|D|Saved servers in Tools; no auto-detect
HUD|Speed, day counter, biome|P|Behavior pack
HUD|Boss bar, scoreboard, subtitles|U|Part of the game screen
Combat|Custom crosshair|D|Tools makes a resource pack; needs Minecraft's crosshair on
Combat|Hit color and hit indicator|U|Needs combat events
Combat|Combo and combat timer|P|Behavior pack events
Combat|Damage feedback|P|Resource pack
Movement|Toggle sprint and sneak|U|Use Minecraft's own touch settings
Movement|Zoom|U|Needs access to the game camera
Movement|Free look and snap look|U|Needs access to the game camera
Movement|Camera sensitivity|U|Set it in Minecraft settings
Visual|Crosshair color and size|D|Resource pack made in Tools
Visual|Fullbright look|P|Resource pack
Visual|Fog, sky, saturation|P|Resource pack
Visual|Particles and block outline|P|Resource pack
Visual|Motion blur|U|Needs the game renderer
Visual|Shader loader|U|Not available on Bedrock mobile
Visual|Chunk borders|U|Built into Minecraft already
Visual|Resource pack import|D|Hands a .mcpack to Minecraft
Visual|Skin preview|P|App side, not built yet
World|Waypoints|D|Manual list in Tools
World|Coordinate converter|W|Overworld and Nether, in Tools
World|Death waypoint|P|Behavior pack
World|Minimap|U|Needs world data
World|Text shortcuts|D|Saved text you can copy
World|Join and leave notifications|P|Behavior pack
Mobile|Floating HUD overlay|W|Draws over Minecraft
Mobile|Move HUD by touch|W|Drag it, position is saved
Mobile|HUD size and opacity|W|Sliders on the HUD tab
Mobile|Left-hand layout|W|HUD can sit on the right side
Mobile|Battery info|W|Phone battery
Mobile|Device temperature|W|Battery temperature
Mobile|RAM info|W|Free phone memory
Mobile|Device FPS monitor|P|Not built yet
Performance|FPS unlocker|U|Cannot change the game frame limit
Performance|Render distance presets|P|Minecraft's options file is protected
Performance|Memory monitor|W|RAM in the HUD
Performance|Thermal warning|W|Shows HOT in the HUD
Performance|Crash diagnostics|P|Not built yet
Interface|Search features|W|This screen
Interface|Module profiles|W|Tools tab
Interface|Accent themes|W|Cyan, Purple, Red, White
Interface|Import and export|W|Backup in Tools
Interface|Reset settings|W|Info tab
Interface|Favorites and font selector|P|Not built yet
Themes|AMOLED black base|W|Default look
Themes|Minimal white theme|P|Not built yet
Themes|RGB animated, sounds, splash|P|Not built yet
Launcher|One-tap launch|W|Opens Minecraft Bedrock
Launcher|Game version display|W|Home tab
Launcher|Client dashboard|W|Home tab
Launcher|Permissions manager|D|Shows overlay permission status
Launcher|Add server to Minecraft|W|Uses Minecraft's add-server link
Launcher|Profile manager|W|Save and load HUD setups
Launcher|Backup and restore|W|Share or paste a backup
Launcher|Diagnostics|W|Info tab
Launcher|Changelog|W|Info tab
Launcher|Offline mode|W|Everything is stored on the phone
Launcher|Update checker|P|Needs the internet permission
Launcher|Arabic and right-to-left|P|Not built yet
Extras|Per-server configs, cloud backup|P|Not built yet
Extras|Chat customization|U|Game screen
Not offered|Kill Aura, auto clicker, X-ray, reach, anti-cheat bypass|U|Never offered
"""
EOF
cat > app/src/main/java/com/twoclient/app/Packs.kt <<'EOF'
package com.twoclient.app
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.os.Build
import android.provider.MediaStore
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
fun crosshairPack(color: Int, size: Int, dot: Boolean): ByteArray {
    val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
    val c = Canvas(bmp)
    val paint = Paint()
    paint.color = color
    val t = maxOf(2, size / 8).toFloat()
    val m = size / 2f
    if (dot) {
        c.drawRect(m - t, m - t, m + t, m + t, paint)
    } else {
        c.drawRect(0f, m - t / 2, size.toFloat(), m + t / 2, paint)
        c.drawRect(m - t / 2, 0f, m + t / 2, size.toFloat(), paint)
    }
    val png = ByteArrayOutputStream()
    bmp.compress(Bitmap.CompressFormat.PNG, 100, png)
    val manifest = "{\"format_version\":2,\"header\":{\"name\":\"TWO CLIENT Crosshair\",\"description\":\"Made by TWO CLIENT\",\"uuid\":\"" +
        UUID.randomUUID() + "\",\"version\":[1,0,0],\"min_engine_version\":[1,16,0]},\"modules\":[{\"type\":\"resources\",\"uuid\":\"" +
        UUID.randomUUID() + "\",\"version\":[1,0,0]}]}"
    val out = ByteArrayOutputStream()
    ZipOutputStream(out).use { z ->
        z.putNextEntry(ZipEntry("manifest.json"))
        z.write(manifest.toByteArray())
        z.closeEntry()
        z.putNextEntry(ZipEntry("textures/ui/cross_hair.png"))
        z.write(png.toByteArray())
        z.closeEntry()
    }
    return out.toByteArray()
}
fun saveAndOpenPack(ctx: Context, name: String, bytes: ByteArray) {
    if (Build.VERSION.SDK_INT < 29) {
        toast(ctx, "This needs Android 10 or newer")
        return
    }
    val v = ContentValues()
    v.put(MediaStore.Downloads.DISPLAY_NAME, name)
    v.put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
    val uri = ctx.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)
    if (uri == null) {
        toast(ctx, "Could not save the pack")
        return
    }
    ctx.contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
    val i = Intent(Intent.ACTION_VIEW)
    i.setDataAndType(uri, "application/octet-stream")
    i.setPackage(MC)
    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    try {
        ctx.startActivity(i)
    } catch (e: Exception) {
        toast(ctx, "Saved to Downloads as " + name + ". Open it with Minecraft.")
    }
}
EOF
cat > app/src/main/java/com/twoclient/app/MainActivity.kt <<'EOF'
package com.twoclient.app
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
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
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import kotlinx.coroutines.delay
import org.json.JSONArray
import org.json.JSONObject
const val MC = "com.mojang.minecraftpe"
val Panel = Color(0xFF0D1316)
object UiState {
    var theme by mutableIntStateOf(0)
}
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        UiState.theme = Prefs(this).i("theme", 0)
        setContent { App() }
    }
}
fun toast(c: Context, m: String) = Toast.makeText(c, m, Toast.LENGTH_LONG).show()
fun copyText(c: Context, s: String) {
    val cm = c.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    cm.setPrimaryClip(ClipData.newPlainText("two", s))
    toast(c, "Copied")
}
fun mcVersion(c: Context): String? = try {
    c.packageManager.getPackageInfo(MC, 0).versionName
} catch (e: Exception) {
    null
}
@Composable
fun App() {
    var tab by remember { mutableIntStateOf(0) }
    val names = listOf("Home", "HUD", "Features", "Tools", "Info")
    val glyphs = listOf("H", "U", "F", "T", "i")
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Color(accentOf(UiState.theme)),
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
                            label = { Text(n, fontSize = 11.sp) }
                        )
                    }
                }
            }
        ) { pad ->
            Column(Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp)) {
                when (tab) {
                    0 -> Home()
                    1 -> HudTab()
                    2 -> Features()
                    3 -> Tools()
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
fun Field(v: String, onV: (String) -> Unit, label: String) {
    OutlinedTextField(
        value = v,
        onValueChange = onV,
        label = { Text(label) },
        singleLine = true,
        modifier = Modifier.fillMaxWidth()
    )
}
@Composable
fun Home() {
    val ctx = LocalContext.current
    var running by remember { mutableStateOf(HudService.running) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) importPack(ctx, uri)
    }
    Text("TWO CLIENT", fontSize = 28.sp, fontWeight = FontWeight.ExtraBold, color = MaterialTheme.colorScheme.primary)
    Text("v0.3.0 - companion + overlay HUD", color = Color.Gray)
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
    var parts by remember { mutableStateOf(HudService.buildParts(ctx)) }
    LaunchedEffect(Unit) {
        while (true) {
            parts = HudService.buildParts(ctx)
            delay(1000)
        }
    }
    var scale by remember { mutableFloatStateOf(p.f("scale", 1f)) }
    var op by remember { mutableFloatStateOf(p.f("opacity", 0.4f)) }
    val accent = Color(accentOf(UiState.theme))
    Text("HUD", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Text("Preview of the overlay (Figma watermark style)", color = Color.Gray, fontSize = 12.sp)
    Spacer(Modifier.height(6.dp))
    Box2 {
        Column(Modifier.fillMaxWidth().background(Color(0xFF6FB1FF), RoundedCornerShape(8.dp)).padding(12.dp)) {
            val txt = buildAnnotatedString {
                parts.forEachIndexed { i, s ->
                    if (i > 0) withStyle(SpanStyle(color = Color(0x80FFFFFF))) { append("  |  ") }
                    if (i == 0 && p.b("w_brand")) {
                        withStyle(SpanStyle(color = accent)) { append(s) }
                    } else {
                        append(s)
                    }
                }
            }
            Text(
                if (parts.isEmpty()) AnnotatedString("HUD (no widgets on)") else txt,
                color = Color.White,
                fontWeight = FontWeight.Medium,
                fontSize = (15 * scale).sp,
                modifier = Modifier.background(Color(0xFF000000).copy(alpha = op), RoundedCornerShape(4.dp)).padding(horizontal = 10.dp, vertical = 6.dp)
            )
        }
    }
    Box2 {
        Text("Accent theme", fontWeight = FontWeight.SemiBold)
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            THEMES.forEachIndexed { i, t ->
                FilterChip(
                    selected = UiState.theme == i,
                    onClick = {
                        UiState.theme = i
                        p.setI("theme", i)
                    },
                    label = { Text(t.first, fontSize = 12.sp) }
                )
            }
        }
    }
    Box2 {
        SwitchRow("Brand tag", "TWO CLIENT label", "w_brand")
        SwitchRow("Clock", "Phone time", "w_clock")
        SwitchRow("Session timer", "Time since the HUD started", "w_session")
        SwitchRow("Battery", "Phone battery level", "w_battery")
        SwitchRow("Device temperature", "Battery temperature", "w_temp", false)
        SwitchRow("Free RAM", "Phone memory available", "w_ram", false)
        SwitchRow("Overheat warning", "Shows HOT when the phone is hot", "w_thermal")
        SwitchRow("Right-side HUD", "Left-hand layout. Restart the HUD to apply.", "w_right", false)
    }
    Box2 {
        Text("Size")
        Slider(value = scale, onValueChange = {
            scale = it
            p.setF("scale", it)
        }, valueRange = 0.8f..1.8f)
        Text("Background opacity")
        Slider(value = op, onValueChange = {
            op = it
            p.setF("opacity", it)
        }, valueRange = 0.1f..1f)
    }
    Text(
        "Not available: Minecraft FPS, ping, coordinates, armor, potions, health. Android does not let one app read another app's game data. Those need a Minecraft behavior pack, which is not built yet.",
        color = Color.Gray,
        fontSize = 13.sp
    )
}
@Composable
fun Features() {
    var q by remember { mutableStateOf("") }
    var f by remember { mutableStateOf("All") }
    val rows = CATALOG.trim().lines().map { it.split("|") }.filter { it.size >= 4 }
    val labels = mapOf("W" to "Working", "D" to "Partial", "P" to "Planned", "U" to "Unsupported")
    val shown = rows.filter {
        (f == "All" || labels[it[2]] == f) && (q.isBlank() || it[1].contains(q, true) || it[0].contains(q, true))
    }
    Text("Features", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Text("Honest status of every feature in your catalogue", color = Color.Gray, fontSize = 12.sp)
    Spacer(Modifier.height(8.dp))
    Field(q, { q = it }, "Search features")
    Row(Modifier.padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("All", "Working", "Partial", "Planned", "Unsupported").forEach {
            FilterChip(selected = f == it, onClick = { f = it }, label = { Text(it, fontSize = 11.sp) })
        }
    }
    Text(shown.size.toString() + " of " + rows.size + " features", color = Color.Gray, fontSize = 12.sp)
    Spacer(Modifier.height(6.dp))
    Box2 {
        if (shown.isEmpty()) Text("No features match", color = Color.Gray)
        shown.forEach { r ->
            val col = when (r[2]) {
                "W" -> MaterialTheme.colorScheme.primary
                "D" -> Color(0xFFFFC857)
                "P" -> Color(0xFF7FA6B5)
                else -> Color(0xFFFF8A8A)
            }
            Column(Modifier.padding(vertical = 6.dp)) {
                Row {
                    Text(r[1], fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                    Text(labels[r[2]] ?: "", color = col, fontSize = 12.sp)
                }
                Text(r[0] + " - " + r[3], color = Color.Gray, fontSize = 12.sp)
            }
        }
    }
}
@Composable
fun ListSection(title: String, key: String, hint: String, copy: Boolean) {
    val ctx = LocalContext.current
    val p = Prefs(ctx)
    var items by remember { mutableStateOf(p.list(key)) }
    var text by remember { mutableStateOf("") }
    Box2 {
        Text(title, fontWeight = FontWeight.Bold)
        Field(text, { text = it }, hint)
        Spacer(Modifier.height(6.dp))
        Button(onClick = {
            if (text.isNotBlank()) {
                items = items + text.trim()
                p.setList(key, items)
                text = ""
            }
        }) { Text("Add") }
        items.forEachIndexed { idx, s ->
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(s, modifier = Modifier.weight(1f))
                if (copy) TextButton(onClick = { copyText(ctx, s) }) { Text("Copy") }
                TextButton(onClick = {
                    items = items.filterIndexed { j, _ -> j != idx }
                    p.setList(key, items)
                }) { Text("Delete") }
            }
        }
        if (items.isEmpty()) Text("Nothing saved yet", color = Color.Gray, fontSize = 12.sp)
    }
}
fun addServer(ctx: Context, s: String) {
    val parts = s.split("|")
    val uri = "minecraft://?addExternalServer=" + Uri.encode(parts[0]) + "|" + parts.getOrElse(1) { "" }
    try {
        ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(uri)).setPackage(MC))
    } catch (e: Exception) {
        toast(ctx, "Minecraft could not open the add-server link")
    }
}
@Composable
fun Servers() {
    val ctx = LocalContext.current
    val p = Prefs(ctx)
    var items by remember { mutableStateOf(p.list("servers")) }
    var name by remember { mutableStateOf("") }
    var host by remember { mutableStateOf("") }
    var port by remember { mutableStateOf("19132") }
    Box2 {
        Text("Servers", fontWeight = FontWeight.Bold)
        Field(name, { name = it }, "Name")
        Field(host, { host = it }, "Address")
        Field(port, { port = it }, "Port")
        Spacer(Modifier.height(6.dp))
        Button(onClick = {
            if (name.isNotBlank() && host.isNotBlank() && port.toIntOrNull() != null) {
                items = items + (name.trim() + "|" + host.trim() + ":" + port.trim())
                p.setList("servers", items)
                name = ""
                host = ""
            } else {
                toast(ctx, "Fill in name and address. Port must be a number.")
            }
        }) { Text("Save server") }
        items.forEachIndexed { idx, s ->
            val parts = s.split("|")
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(parts[0], fontWeight = FontWeight.SemiBold)
                    Text(parts.getOrElse(1) { "" }, color = Color.Gray, fontSize = 12.sp)
                }
                TextButton(onClick = { addServer(ctx, s) }) { Text("Add to MC") }
                TextButton(onClick = {
                    items = items.filterIndexed { j, _ -> j != idx }
                    p.setList("servers", items)
                }) { Text("Delete") }
            }
        }
        if (items.isEmpty()) Text("No servers saved", color = Color.Gray, fontSize = 12.sp)
    }
}
@Composable
fun ProfilesBox() {
    val ctx = LocalContext.current
    val p = Prefs(ctx)
    var data by remember { mutableStateOf(JSONObject(p.s("profiles", "{}"))) }
    var names by remember { mutableStateOf(data.keys().asSequence().toList()) }
    var name by remember { mutableStateOf("") }
    fun persist() {
        p.setS("profiles", data.toString())
        names = data.keys().asSequence().toList()
    }
    Box2 {
        Text("Profiles (HUD setups)", fontWeight = FontWeight.Bold)
        Field(name, { name = it }, "Profile name")
        Spacer(Modifier.height(6.dp))
        Button(onClick = {
            if (name.isNotBlank()) {
                data.put(name.trim(), p.snapshot())
                persist()
                name = ""
            }
        }) { Text("Save current HUD as profile") }
        names.forEach { n ->
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(n, modifier = Modifier.weight(1f))
                TextButton(onClick = {
                    p.applySnapshot(data.getJSONObject(n))
                    UiState.theme = p.i("theme", 0)
                    toast(ctx, "Loaded $n")
                }) { Text("Load") }
                TextButton(onClick = {
                    data.remove(n)
                    persist()
                }) { Text("Delete") }
            }
        }
        if (names.isEmpty()) Text("No profiles saved", color = Color.Gray, fontSize = 12.sp)
    }
}
@Composable
fun BackupBox() {
    val ctx = LocalContext.current
    val p = Prefs(ctx)
    val lists = listOf("servers", "waypoints", "shortcuts")
    Box2 {
        Text("Backup", fontWeight = FontWeight.Bold)
        Text("Export shares a text backup. Import reads a backup you copied.", color = Color.Gray, fontSize = 12.sp)
        Spacer(Modifier.height(6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = {
                val o = JSONObject()
                o.put("settings", p.snapshot())
                o.put("profiles", JSONObject(p.s("profiles", "{}")))
                lists.forEach { o.put(it, JSONArray(p.list(it))) }
                val i = Intent(Intent.ACTION_SEND)
                i.type = "text/plain"
                i.putExtra(Intent.EXTRA_TEXT, o.toString())
                ctx.startActivity(Intent.createChooser(i, "Export backup"))
            }) { Text("Export") }
            OutlinedButton(onClick = {
                try {
                    val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    val t = cm.primaryClip?.getItemAt(0)?.text?.toString() ?: ""
                    val o = JSONObject(t)
                    p.applySnapshot(o.getJSONObject("settings"))
                    p.setS("profiles", o.getJSONObject("profiles").toString())
                    lists.forEach {
                        val a = o.getJSONArray(it)
                        p.setList(it, List(a.length()) { n -> a.getString(n) })
                    }
                    UiState.theme = p.i("theme", 0)
                    toast(ctx, "Imported. Switch tabs to refresh the lists.")
                } catch (e: Exception) {
                    toast(ctx, "The clipboard does not hold a TWO CLIENT backup")
                }
            }) { Text("Import from clipboard") }
        }
    }
}
@Composable
fun CrosshairBox() {
    val ctx = LocalContext.current
    var ci by remember { mutableIntStateOf(0) }
    var big by remember { mutableStateOf(true) }
    var dot by remember { mutableStateOf(false) }
    Box2 {
        Text("Crosshair pack", fontWeight = FontWeight.Bold)
        Text(
            "Makes a real Bedrock resource pack and hands it to Minecraft. Then turn it on in Minecraft's Global Resources. It only shows when Minecraft's own crosshair is visible.",
            color = Color.Gray,
            fontSize = 12.sp
        )
        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            THEMES.forEachIndexed { i, t ->
                FilterChip(selected = ci == i, onClick = { ci = i }, label = { Text(t.first, fontSize = 11.sp) })
            }
        }
        Row(Modifier.padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterChip(selected = big, onClick = { big = !big }, label = { Text("Large", fontSize = 11.sp) })
            FilterChip(selected = dot, onClick = { dot = !dot }, label = { Text("Dot shape", fontSize = 11.sp) })
        }
        Button(onClick = {
            val bytes = crosshairPack(THEMES[ci].second.toInt(), if (big) 32 else 16, dot)
            saveAndOpenPack(ctx, "TwoClient_Crosshair.mcpack", bytes)
        }) { Text("Create and send to Minecraft") }
    }
}
@Composable
fun Converter() {
    val ctx = LocalContext.current
    var x by remember { mutableStateOf("") }
    var z by remember { mutableStateOf("") }
    var res by remember { mutableStateOf("") }
    Box2 {
        Text("Nether coordinate converter", fontWeight = FontWeight.Bold)
        Field(x, { x = it }, "X")
        Field(z, { z = it }, "Z")
        Spacer(Modifier.height(6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = {
                val a = x.toDoubleOrNull()
                val b = z.toDoubleOrNull()
                if (a == null || b == null) toast(ctx, "Enter numbers for X and Z")
                else res = "Nether: X " + Math.floor(a / 8).toLong() + "  Z " + Math.floor(b / 8).toLong()
            }) { Text("To Nether") }
            OutlinedButton(onClick = {
                val a = x.toDoubleOrNull()
                val b = z.toDoubleOrNull()
                if (a == null || b == null) toast(ctx, "Enter numbers for X and Z")
                else res = "Overworld: X " + (a * 8).toLong() + "  Z " + (b * 8).toLong()
            }) { Text("To Overworld") }
        }
        if (res.isNotEmpty()) Text(res, color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(top = 6.dp))
    }
}
@Composable
fun Tools() {
    Text("Tools", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Spacer(Modifier.height(8.dp))
    CrosshairBox()
    Servers()
    ProfilesBox()
    ListSection("Waypoints (manual)", "waypoints", "Name and coordinates, e.g. Base 120 64 -300", true)
    Converter()
    ListSection("Text shortcuts", "shortcuts", "A message you often send", true)
    BackupBox()
}
@Composable
fun Info() {
    val ctx = LocalContext.current
    val bi = ctx.registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
    val t = bi?.getIntExtra(android.os.BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
    val mi = android.app.ActivityManager.MemoryInfo()
    (ctx.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager).getMemoryInfo(mi)
    Text("Diagnostics", fontSize = 22.sp, fontWeight = FontWeight.Bold)
    Spacer(Modifier.height(8.dp))
    Box2 {
        Text("App version: 0.3.0")
        Text("Android: " + Build.VERSION.RELEASE + " (API " + Build.VERSION.SDK_INT + ")")
        Text("Device: " + Build.MANUFACTURER + " " + Build.MODEL)
        Text("Minecraft: " + (mcVersion(ctx) ?: "not installed"))
        Text("Overlay permission: " + (if (Settings.canDrawOverlays(ctx)) "granted" else "not granted"))
        Text("HUD running: " + HudService.running)
        Text("RAM: " + (mi.availMem / 1048576) + " MB free of " + (mi.totalMem / 1048576) + " MB")
        if (t > 0) Text("Battery temperature: " + (t / 10.0) + " C")
    }
    Box2 {
        Text("Changelog", fontWeight = FontWeight.Bold)
        Text("0.3.0: Figma-style HUD, accent themes, Features list, servers, profiles, waypoints, crosshair pack, converter, backup, overheat warning, right-side HUD.", color = Color.Gray, fontSize = 13.sp)
        Text("0.2.0: First working build with overlay HUD and launch.", color = Color.Gray, fontSize = 13.sp)
    }
    OutlinedButton(
        onClick = {
            Prefs(ctx).clear()
            UiState.theme = 0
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
echo "TWO CLIENT v0.3 sources written"

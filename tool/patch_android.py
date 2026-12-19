"""Ajusta o projeto Android gerado pelo `flutter create` no CI.

- Permissões e visibilidade do RetroArch no manifesto.
- Nome visível do app: OpenRetroPlay (applicationId NÃO muda).
- Ícone novo: os PNGs ficam no repo como texto base64 (tool/icons/*.b64,
  gerados a partir da arte original recortada/redimensionada) e são
  decodificados aqui para os mipmaps + adaptive icon.
"""
import base64
import os
import re

MANIFEST = "android/app/src/main/AndroidManifest.xml"
RES = "android/app/src/main/res"

s = open(MANIFEST, encoding="utf-8").read()

extra = """
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
    <queries>
        <package android:name="com.retroarch"/>
        <package android:name="com.retroarch.aarch64"/>
    </queries>
"""
if "MANAGE_EXTERNAL_STORAGE" not in s:
    s = s.replace("<application", extra + "    <application", 1)

# Nome visível (android:label) sem tocar no applicationId.
s = re.sub(r'android:label="[^"]*"', 'android:label="OpenRetroPlay"', s, count=1)
# Ícone redondo usa o mesmo ícone.
if "android:roundIcon" not in s:
    s = s.replace(
        'android:icon="@mipmap/ic_launcher"',
        'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher"',
        1,
    )

# FileProvider: permite abrir o instalador do Android com o APK do
# RetroArch baixado pelo app (content:// em vez de file://).
provider = """
        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths"/>
        </provider>
"""
if "FileProvider" not in s:
    s = s.replace("</application>", provider + "    </application>", 1)

open(MANIFEST, "w", encoding="utf-8").write(s)

os.makedirs(os.path.join(RES, "xml"), exist_ok=True)
with open(os.path.join(RES, "xml", "file_paths.xml"), "w", encoding="utf-8") as f:
    f.write(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<paths>\n"
        '    <files-path name="internal" path="."/>\n'
        '    <cache-path name="cache" path="."/>\n'
        '    <external-path name="external" path="."/>\n'
        "</paths>\n"
    )


def write_b64(src, dst):
    data = base64.b64decode(open(src, encoding="utf-8").read())
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "wb") as f:
        f.write(data)


# Ícones legados por densidade.
for density, size in [
    ("mdpi", 48),
    ("hdpi", 72),
    ("xhdpi", 96),
    ("xxhdpi", 144),
    ("xxxhdpi", 192),
]:
    write_b64(
        f"tool/icons/ic_launcher_{size}.png.b64",
        os.path.join(RES, f"mipmap-{density}", "ic_launcher.png"),
    )

# Adaptive icon (Android 8+): fundo sólido da cor da arte + frente.
write_b64(
    "tool/icons/ic_launcher_foreground_432.png.b64",
    os.path.join(RES, "drawable-xxxhdpi", "ic_launcher_foreground.png"),
)
os.makedirs(os.path.join(RES, "values"), exist_ok=True)
with open(os.path.join(RES, "values", "ic_launcher_colors.xml"), "w", encoding="utf-8") as f:
    f.write(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        '    <color name="ic_launcher_background">#362C4F</color>\n'
        "</resources>\n"
    )
os.makedirs(os.path.join(RES, "mipmap-anydpi-v26"), exist_ok=True)
adaptive = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@drawable/ic_launcher_foreground"/>\n'
    "</adaptive-icon>\n"
)
for name in ("ic_launcher.xml",):
    with open(os.path.join(RES, "mipmap-anydpi-v26", name), "w", encoding="utf-8") as f:
        f.write(adaptive)

print("manifest + icone ok")


# Canal nativo (MethodChannel "openretroplay/native"): detectar o
# RetroArch, abrir o app, permissão de instalar e instalador Android.
# Reescreve o MainActivity.kt gerado mantendo o package original
# (applicationId não muda).
import glob

for kt in glob.glob("android/app/src/main/kotlin/**/MainActivity.kt", recursive=True):
    pkg = None
    for line in open(kt, encoding="utf-8"):
        if line.startswith("package "):
            pkg = line.split()[1].strip()
            break
    if not pkg:
        continue
    code = f"""package {pkg}

import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.view.InputDevice
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.os.BatteryManager
import android.os.StatFs
import android.os.Build
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.sin
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {{
    @Volatile private var ambientRunning = false
    private var ambientThread: Thread? = null

    // Musica ambiente propria do app: acorde suave gerado por
    // sintese (nenhuma musica de jogo/marca), volume bem baixo.
    private fun startAmbient() {{
        if (ambientRunning) return
        ambientRunning = true
        ambientThread = Thread {{
            val rate = 22050
            val seconds = 16
            val total = rate * seconds
            val buffer = ShortArray(total)
            // Progressao calma Am - F - C - G (frequencias em Hz).
            val chords = arrayOf(
                doubleArrayOf(220.0, 261.63, 329.63),
                doubleArrayOf(174.61, 220.0, 261.63),
                doubleArrayOf(261.63, 329.63, 392.0),
                doubleArrayOf(196.0, 246.94, 293.66)
            )
            for (i in 0 until total) {{
                val t = i.toDouble() / rate
                val chord = chords[((t / 4).toInt()) % chords.size]
                val local = (t % 4.0) / 4.0
                val env = sin(PI * local) // sobe e desce suave
                var v = 0.0
                for (f in chord) v += sin(2 * PI * f * t)
                v = v / chord.size * env * 0.10
                buffer[i] = (v * Short.MAX_VALUE).toInt().toShort()
            }}
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(buffer.size * 2)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
            try {{
                track.play()
                while (ambientRunning) {{
                    var off = 0
                    while (ambientRunning && off < buffer.size) {{
                        val n = track.write(buffer, off, buffer.size - off)
                        if (n <= 0) break
                        off += n
                    }}
                }}
            }} catch (e: Exception) {{
            }} finally {{
                try {{ track.stop() }} catch (e: Exception) {{}}
                track.release()
            }}
        }}
        ambientThread?.isDaemon = true
        ambientThread?.start()
    }}

    private fun stopAmbient() {{
        ambientRunning = false
    }}

    // Som curto de navegacao/toque gerado pelo app (sintese, sem
    // arquivo). Sai pelo canal de midia, igual ao ambiente, entao
    // nao depende dos sons de toque do sistema.
    private fun playTone(confirm: Boolean) {{
        Thread {{
            try {{
                val rate = 22050
                val millis = if (confirm) 140 else 70
                val total = rate * millis / 1000
                val buffer = ShortArray(total)
                val freq = if (confirm) 880.0 else 660.0
                for (i in 0 until total) {{
                    val t = i.toDouble() / rate
                    val env = 1.0 - i.toDouble() / total
                    val v = sin(2 * PI * freq * t) * env * 0.35
                    buffer[i] = (v * Short.MAX_VALUE).toInt().toShort()
                }}
                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setSampleRate(rate)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(buffer.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
                track.write(buffer, 0, buffer.size)
                track.play()
                Thread.sleep((millis + 80).toLong())
                try {{ track.stop() }} catch (e: Exception) {{}}
                track.release()
            }} catch (e: Exception) {{
            }}
        }}.apply {{ isDaemon = true }}.start()
    }}

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "openretroplay/native")
            .setMethodCallHandler {{ call, result ->
                try {{
                    when (call.method) {{
                        "isInstalled" -> {{
                            val pkg = call.argument<String>("package")!!
                            val ok = try {{
                                packageManager.getPackageInfo(pkg, 0)
                                true
                            }} catch (e: Exception) {{
                                false
                            }}
                            result.success(ok)
                        }}
                        "openApp" -> {{
                            val pkg = call.argument<String>("package")!!
                            val intent = packageManager.getLaunchIntentForPackage(pkg)
                                ?: throw Exception("app nao encontrado")
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }}
                        "canRequestInstalls" -> {{
                            val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                packageManager.canRequestPackageInstalls()
                            }} else {{
                                true
                            }}
                            result.success(ok)
                        }}
                        "openInstallSettings" -> {{
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                            }}
                            result.success(true)
                        }}
                        "installApk" -> {{
                            val path = call.argument<String>("path")!!
                            val uri = FileProvider.getUriForFile(
                                this, "$packageName.fileprovider", File(path)
                            )
                            val intent = Intent(Intent.ACTION_VIEW)
                            intent.setDataAndType(
                                uri, "application/vnd.android.package-archive"
                            )
                            intent.addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_ACTIVITY_NEW_TASK
                            )
                            startActivity(intent)
                            result.success(true)
                        }}
                        "isTv" -> {{
                            val uiMode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                            result.success(
                                uiMode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
                            )
                        }}
                        "setImmersive" -> {{
                            val enabled = call.argument<Boolean>("enabled") ?: false
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {{
                                val controller = window.insetsController
                                if (enabled) {{
                                    controller?.hide(WindowInsets.Type.systemBars())
                                    controller?.systemBarsBehavior =
                                        WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                                }} else {{
                                    controller?.show(WindowInsets.Type.systemBars())
                                }}
                            }}
                            result.success(true)
                        }}
                        "battery" -> {{
                            val bm = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                            val level = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
                            val charging = bm.isCharging
                            result.success(mapOf("level" to level, "charging" to charging))
                        }}
                        "freeSpace" -> {{
                            val stat = StatFs(android.os.Environment.getDataDirectory().path)
                            result.success(stat.availableBytes)
                        }}
                        "startAmbient" -> {{
                            startAmbient()
                            result.success(true)
                        }}
                        "stopAmbient" -> {{
                            stopAmbient()
                            result.success(true)
                        }}
                        "setKeepScreenOn" -> {{
                            val on = call.argument<Boolean>("enabled") ?: false
                            runOnUiThread {{
                                if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                                else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }}
                            result.success(true)
                        }}
                        "packageVersion" -> {{
                            val pkg = call.argument<String>("package")!!
                            val v = try {{
                                packageManager.getPackageInfo(pkg, 0).versionName
                            }} catch (e: Exception) {{ null }}
                            result.success(v)
                        }}
                        "hasGamepad" -> {{
                            var found = false
                            for (id in InputDevice.getDeviceIds()) {{
                                val dev = InputDevice.getDevice(id) ?: continue
                                val src = dev.sources
                                if ((src and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
                                    (src and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK) {{
                                    found = true
                                    break
                                }}
                            }}
                            result.success(found)
                        }}
                        "playTone" -> {{
                            playTone(call.argument<Boolean>("confirm") ?: false)
                            result.success(true)
                        }}
                        else -> result.notImplemented()
                    }}
                }} catch (e: Exception) {{
                    result.error("native_error", e.message, null)
                }}
            }}
    }}
}}
"""
    open(kt, "w", encoding="utf-8").write(code)
    print("MainActivity ok:", kt)


# TV Box: não exigir tela de toque; declarar leanback opcional.
s = open(MANIFEST, encoding="utf-8").read()
features = """
    <uses-feature android:name="android.software.leanback" android:required="false"/>
    <uses-feature android:name="android.hardware.touchscreen" android:required="false"/>
"""
if "leanback" not in s:
    s = s.replace("<application", features + "    <application", 1)
    open(MANIFEST, "w", encoding="utf-8").write(s)
print("tv features ok")

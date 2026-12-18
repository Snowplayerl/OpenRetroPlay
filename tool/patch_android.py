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

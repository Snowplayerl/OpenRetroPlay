"""Ajusta o AndroidManifest gerado pelo `flutter create` (permissões e visibilidade do RetroArch)."""
p = "android/app/src/main/AndroidManifest.xml"
s = open(p, encoding="utf-8").read()
extra = """
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>
    <queries>
        <package android:name="com.retroarch"/>
        <package android:name="com.retroarch.aarch64"/>
    </queries>
"""
if "MANAGE_EXTERNAL_STORAGE" not in s:
    s = s.replace("<application", extra + "    <application", 1)
    open(p, "w", encoding="utf-8").write(s)
print("manifest ok")
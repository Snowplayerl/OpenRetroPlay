# Third-party notices

- RetroArch / Libretro: GPLv3. Used as an external program and not redistributed in this repository. https://www.retroarch.com
  The in-app installer downloads the official RetroArch APK from the Libretro buildbot (buildbot.libretro.com) at the user's request; the APK is not bundled here.
- Libretro cores: each core has its own license (some are non-commercial). They are downloaded by the user inside RetroArch.
- Cover art: fetched at runtime from the libretro-thumbnails project (github.com/libretro-thumbnails) for the user's own library; not redistributed here.
- Homebrew catalog: every entry in `lib/data/homebrew_catalog.dart` must have a verified free-distribution license/permission from its author, with the license page linked in the entry. Downloads come straight from the author's source. No commercial ROMs, hack ROMs or BIOS files are linked or hosted.
- Dart/Flutter packages (sqflite, sqflite_common_ffi, sqlite3_flutter_libs, path, file_picker, permission_handler, android_intent_plus, url_launcher, archive, crypto): check each package's license on pub.dev before distributing.

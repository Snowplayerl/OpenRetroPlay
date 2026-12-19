# OpenRetroPlay

A free, open-source retro game launcher for Android. No ads, no subscriptions, no locked features.
It does not include ROMs, BIOS files or emulator cores. Emulation is handled by **RetroArch** (a separate app), which this project launches with the right core and ROM.

## Features (v0.2)
- Library by console (26 systems), search, favorites, recents and a
  "continue playing" row; console-style wide-screen layout with
  gamepad navigation, blurred cover background and button hints.
- Automatic `OpenRetroPlay/ROMs` folder with one subfolder per
  console (you can also pick another folder manually).
- Automatic covers from libretro-thumbnails, manual covers from the
  gallery, or reuse another game's cover (handy for hack ROMs).
- Detects RetroArch, installs it in-app from the official Libretro
  buildbot, and includes a cores guide (which core to download per
  console, inside RetroArch).
- Homebrew section: free games with verified author permission,
  downloaded straight from the author's source into your library.
  No commercial ROMs, no hack ROMs, no BIOS — ever.
- Sort/filter (name, console, favorites, recents, missing cover),
  estimated play time, duplicate detection, save organizing,
  library statistics, backup export/import (favorites, manual
  covers, play time), themes/accent colors, adjustable cover size,
  navigation sounds (toggleable), TV mode (fullscreen on TV Boxes),
  on-screen gamepad keyboard for search, and in-app update checks
  against this repo's GitHub Releases.

## Building the APK
1. Go to the **Actions** tab on GitHub, open the **Build** workflow and tap **Run workflow**.
2. When it finishes, the APK is available under *Artifacts* (`openretroplay-apk`).

## Usage
Open the app and allow file access so it can create the `OpenRetroPlay/ROMs` folder (one subfolder per console). Put your own game files there, install RetroArch from inside the app if needed, download the cores you need inside RetroArch (see the in-app cores guide), and play.

## License
GPL-3.0-or-later. See THIRD_PARTY.md.

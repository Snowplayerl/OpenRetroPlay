# OpenRetroPlay

A free, open-source retro game launcher for Android. No ads, no subscriptions, no locked features.
It does not include ROMs, BIOS files or emulator cores. Emulation is handled by **RetroArch** (a separate app), which this project launches with the right core and ROM.

## Current status (v0.1)
Implemented: library by console, search, favorites, recents, folder scanning, launching RetroArch, automatic covers (libretro-thumbnails) with a manual cover option, console-style wide-screen layout with gamepad navigation, blurred cover background, automatic `OpenRetroPlay/ROMs` folder with per-console subfolders, RetroArch detection, in-app RetroArch installation from the official Libretro buildbot, and a cores guide.
Not implemented yet: homebrew gallery, custom button mapping, dedicated TV mode, Windows version.

## Building the APK
1. Go to the **Actions** tab on GitHub, open the **Build** workflow and tap **Run workflow**.
2. When it finishes, the APK is available under *Artifacts*.

## Usage
Open the app and allow file access so it can create the `OpenRetroPlay/ROMs` folder (one subfolder per console). Put your own game files there, install RetroArch from inside the app if needed, download the cores you need inside RetroArch (see the in-app cores guide), and play.

## License
GPL-3.0-or-later. See THIRD_PARTY.md.

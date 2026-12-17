# OpenRetroPlay

A free, open-source retro game launcher for Android. No ads, no subscriptions, no locked features.
It does not include ROMs, BIOS files or emulator cores. Emulation is handled by **RetroArch** (a separate app), which this project launches with the right core and ROM.

## Current status (v0.1, NOT YET COMPILED)
Implemented: library by console, search, favorites (long press), recents, folder scanning, launching RetroArch.
**Not implemented yet:** online covers and metadata, homebrew gallery, custom button mapping, automatic RetroArch installation (for now it only opens the download page), dedicated TV mode, Windows version.
This code has not been compiled or tested on a device yet. The tests in `test/` exist but have not been run.

## Building the APK
1. Go to the **Actions** tab on GitHub, open the **Build** workflow and tap **Run workflow**.
2. When it finishes, the APK is available under *Artifacts*.

## Usage
Install RetroArch, download the cores you need inside it, open this app and choose your ROM folder.

## License
GPL-3.0-or-later. See THIRD_PARTY.md.

Note: the internal app name is still "Fliperama Livre" (provisional).
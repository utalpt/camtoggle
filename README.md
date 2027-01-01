<p align="center"><img src="docs/banner.jpg" alt="camtoggle"></p>

# camtoggle

Switch camera mods on and off on the Xiaomi 17 Ultra without a reboot - all from the root manager (KernelSU Next / Magisk), with a WebUI, quick settings tiles and a home screen widget.

## Why another one

This idea is not new. Switching camera mods without a reboot goes back to the Mi 10 Ultra days, when Hugo Gonçalves (God_Lx on Telegram) and Juhana (melodikadi on Telegram) mounted the files of George Kiarie's (GeorgeKiarie on Telegram) mods with scripts and switched them from a quick tile app. Since then it has come a long way, through MacroDroid setups and Mod Tile Manager (MTM) by Alex (JohnTheFarm3r on Telegram) - excellent work, grown in the [@XiaomiUltraCam](https://t.me/XiaomiUltraCam) group with constant feedback, and with plenty of ideas of its own.

I test mods often, so I took everything I learned from all of this and made something to my own measure, run entirely from the root manager - the tiles app comes inside the module, there is nothing else to install. camtoggle is not a replacement for any of them - it is just an alternative. It is open source: anyone can read it, reuse it and adapt it, and it is fun for me to shape it to every new situation.

## Features

**Switching mods**
- One mod on at a time, no reboot: its files are mounted over the camera files and the camera restarts by itself.
- Stability check: if the camera keeps crashing after a mod with libraries (.so) is turned on, the mod is turned off on its own.
- Overlays: a few files on top of a mod (e.g. a new tuning .bin), each with its own switch.
- Files: see which files a mod replaces and whether each one is in use; switch single files off or delete them.
- Files that are not on this ROM are skipped, and can be deleted from the mod (you are also asked after an import).
- New files: a library the ROM does not have, that another file of the mod loads, is added while the mod is on and taken out when it goes off, without a reboot. The same for a settings file whose path is in a camera library. This needs the [NoMount](https://github.com/maxsteeel/nomount) module by maxsteeel (KernelSU and APatch only); without it a mod with such a library is not turned on, and a settings file is skipped.
- Reopens the camera app that was open (Xiaomi camera, MotionCam, GCam...) once the camera is ready again - on by default, can be turned off (Settings → Reopen the camera).
- Apps without mods: choose camera apps that should never run with a mod - if one of them opens the camera while a mod is on, everything goes back to stock and the app opens again (Settings → Apps without mods).
- Mods that replace a system library used inside the camera app also work without a reboot: camera apps open about 1 s slower while such a mod is on.
- Boot: auto (the mod that was on comes back after a reboot) or off (every boot starts on stock).

**Importing**
- Three kinds of zip: camtoggle mods, original Magisk / KernelSU camera mods (converted on the phone), and zips with loose camera files (each file is matched to the phone by its name).
- Quick scan of your mods folders, or browse any folder on the phone.
- Import all new zips at once, in alphabetical order.
- The same zip again updates its mod.
- Files made for another camera module vendor (e.g. Ofilm) are renamed to this phone's (e.g. Semco).

**Root manager**
- ⧉ Module turns any mod into a KernelSU / Magisk module named "camtoggle // name": its Action button switches it on and off, and it installs without a reboot.
- The manager's own Action button turns the last mod you used back on, or goes back to stock.
- The manager module itself installs and updates without a reboot.

**Quick settings tiles and widget**
- Up to 50 quick settings tiles: each new mod or overlay gets one when it is imported, placed straight in the quick settings grid.
- Pick an icon for each tile (camera, video, ISZ, tele, MP, lens, RAW, HDR, LOG, night...) and drag tiles to change the order.
- Home screen widget with the same tiles, a STOCK button and shortcuts to the WebUI.
- Each mod can be in quick settings only, on the widget only, or in both - set per tile in Settings → Quick settings tiles (QS+W / QS / W), e.g. to keep quick settings clean and switch camera mods from a home screen of their own.
- A small pill on top of the screen shows the switch while it runs.

**Sensor modes**
- DCG, DAG, ISZ and high frame rate sensor modes of the Xiaomi 17 Ultra, one at a time, alone or together with a mod.

**WebUI**
- Themes, a help page for each tab, long-press on any button for a short explanation, haptics, and a system log.

## Screenshots

| Mods | Files | Import |
|---|---|---|
| <img src="docs/screenshots/mods.jpg" width="260"> | <img src="docs/screenshots/files.jpg" width="260"> | <img src="docs/screenshots/import.jpg" width="260"> |

| Importing | Sensor modes | Settings |
|---|---|---|
| <img src="docs/screenshots/importing.jpg" width="260"> | <img src="docs/screenshots/sensor.jpg" width="260"> | <img src="docs/screenshots/settings.jpg" width="260"> |

| Tiles | Quick settings | KernelSU Next |
|---|---|---|
| <img src="docs/screenshots/tiles.jpg" width="260"> | <img src="docs/screenshots/quick-settings.jpg" width="260"> | <img src="docs/screenshots/ksu-modules.jpg" width="260"> |

| Widget | Widget switching |
|---|---|
| <img src="docs/screenshots/widget.jpg" width="260"> | <img src="docs/screenshots/widget-switching.jpg" width="260"> |

## Requirements

- Xiaomi 17 Ultra (nezha), rooted.
- Tested on KernelSU Next.
- Magisk: not tested, feedback is welcome. What to expect: a reboot after installing or updating the manager, an app such as [KsuWebUI](https://github.com/adivenxnataly/KsuWebUI) or [MMRL](https://github.com/MMRLApp/MMRL) to open the WebUI, and Magisk 28 or newer for the Action button. Mods that bring a library of their own can't be turned on there.
- Optional: [NoMount](https://github.com/maxsteeel/nomount), only for mods that bring new files (KernelSU and APatch).

## Install

1. Download `camtoggle-manager_<version>.zip` from [Releases](https://github.com/utalpt/camtoggle/releases).
2. Install it in KernelSU Next → Modules → Install. No reboot needed.
3. Open the module's WebUI and import your mod zips (IMPORT → Quick scan or Browse storage).
4. For the tiles and the widget: open the "camtoggle tiles" app once and allow it root (KernelSU → Superuser).

Updates show up in the root manager like for any other module.

## Use

- Turn a mod on or off with its switch in the WebUI, its quick settings tile, the widget, or its Action button in the root manager.
- ⏻ STOCK turns every mod off.
- The ? on each page explains everything on it.
- Home screen shortcuts: in KernelSU Next, long-press a module in the module list → Create WebUI Shortcut (opens this WebUI directly) or Create Action Shortcut (runs its Action button: the manager's turns the last mod on or goes back to stock, a "camtoggle // name" module's switches that mod). The title of the home screen widget also opens the WebUI.

## Build

Every push to `main` builds the manager zip with GitHub Actions (`.github/workflows/build.yml`). To build on the phone, in Termux:

```
pkg install aapt2 apksigner d8 ecj zip
bash tiles/build.sh <versionCode>
bash build-module.sh
```

## Licence

[GPL-3.0](LICENSE). Camera mods belong to their authors and are not included here.

## Contact

[@XiaomiUltraCam](https://t.me/XiaomiUltraCam) on Telegram, or open an issue here.

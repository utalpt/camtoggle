# TODO - camtoggle

## v6.5 (testing)
- [ ] v6.7 (engine 24): new files. A library the ROM does not have, that another file of the mod loads, is added while the mod is ON with the NoMount module (nm rule add / del, common.sh new_*), taken out after the camera restart when it goes OFF. The same for a file in an etc/ folder whose full path is in a camera library of the ROM (kind "read" in newfiles; without NoMount only skipped). Nothing asks for it: skipped as before. No NoMount: the mod is not turned on, with the reason. "Delete file(s) not on this ROM" keeps them. Import of a mod that is also a NoMount-loaded module: its files are unloaded. Checked on the phone Jan 1 (NoMount v2.4.0): a test mod and a real mod with its own library, imported from the WebUI, loaded by the camera service, recorded with it, gone after OFF; the same as an overlay on another mod; deleting files that are not on the ROM; camxoverridesettings.txt in an overlay and in a loose zip. At start the 17U camera service opened the one in /odm, no read of the one in /vendor was seen (it may not show up through NoMount). A reboot with Boot: auto brought the mod, its overlay and both new files back. Left: push, Release, update.json, update with the Update button
- [ ] A mod's own sepolicy.rule and service.sh are still not applied (the import warns). Only worth it if a mod that needs them turns up
- [x] ⧉ Module: convert a mod into a camtoggle module for KSU/Magisk (zip in /sdcard/camtoggle/converted, optionally installed at once)
- [x] IDs: same zip = update; id already used by another zip, or repeated in the folder = id and name from the zip name
- [x] Tiles: reorder by dragging the ≡
- [x] SENSOR: tab shows right away when the WebUI opens
- [x] Hot install on KSU Next: first install and updates without reboot (manager and ⧉ Module modules)
- [x] Update notice in the root manager works (v6.5 -> v6.5.1 from KernelSU Next: Update button, changelog, hot install)
- [x] v6.5.2 Release (install screen auto-close, manager renamed "camtoggle - mod manager") - updated from KernelSU Next
- [x] Update from KernelSU Next: the download is saved as "Download/camtoggle - mod manager-v6.6.zip" (checked Dec 27, v6.5.3 -> v6.6). At each release: publish, turn on update.json, then update the phone with the Update button, not by hand
- [x] README on GitHub: home screen WebUI / Action shortcuts, each tile in quick settings / widget / both
- [x] v6.5.3 (engine 19): a removal started twice emptied the tiles list (Dec 26) - commands that change mods / tiles now take a lock (ct_lock), the second removal says "already removed", an empty id never deletes the overlays folder, Rebuild also fills the quick settings grid and keeps the sensor mode tiles, tile removals and prunes are logged; import warnings are logged and keep the import screen open until read - removals + Import all tested on the phone Dec 26 (every tile change logged, none lost)
- [x] v6.5.3: settings.conf is read, no longer sourced (with two scan folders the shell tried to run a path), and invalid lines are dropped on the next save (Dec 26)
- [x] v6.5.3 (engine 20): system libraries used inside apps (systemXx: libsfplugin_ccodec_utils.so) without a reboot - while the file in place differs from the copy zygote has, camera apps get "wrap.<app>" = LD_PRELOAD of a copy in /data/local/tmp/ct-lib (common.sh app_libs). Measured Dec 26 with a test script on the stock camera: new library loaded, opens in 1952 ms instead of 712 ms. Mounts are hidden from apps on this phone, so wrap alone is not enough. libmediaplayerservice.so (custom2, decouple, HLG1, HLG1OPT) works in mediaserver, no warning any more (checked with custom2). Built-in version confirmed on the stock camera (test4, Dec 26). The app list is right: com.ss.android.ugc.aweme, com.fintech.life, com.samsung.android.ruler / scan3d are GCam builds under other package names (their activity is com.android.camera.CameraImageActivity). Rawr (x17u.rawr.camera.benchmark) confirmed. MotionCam confirmed too, HEVC recorded in it, no crash logged. CHANGELOG approved Dec 26. Released Dec 26
- [x] Next release (v6.5.3): ships the Help "Home screen shortcuts" item and README.txt to users (already on main)
- [x] v6.6 (engine 23): Settings → Apps without mods - a chosen camera app that opens the camera while a mod is ON turns the mod off, restarts the camera and is opened again (ctm.sh guard reads the CameraService log, only while a mod is ON and the list is not empty). Tested on the phone with Rawr (Dec 27): mod turned off, but the reopen showed an empty "Complete action using" - an app with more than one launcher icon gives the system chooser; now the screen that was open is started (also after a normal switch). The app is closed at once when it opens the camera. Confirmed (7 s from opening Rawr to Rawr open again on stock); texts approved Dec 27
- [x] v6.6 (tiles app 28): after a reorder a tile whose mod uses the default icon kept the icon of the mod that was in that slot before (Dec 27, custom2 / decouple with the ISZ icon) - the icon is now always set the first time a tile is drawn; the tiles are redrawn after a reorder or a removal
- [ ] Limitation (KernelSU Next): after a hot install the module list keeps the old state (e.g. the UPDATE tag) until the app is reopened - nothing to do on our side
- [x] Install screen closes by itself after a hot install from the root manager (hotinstall.sh -> ct_autoclose 3; engine 18)
- [x] Public README (intro and credits, features, screenshots, install, use, build, licence, contact) and LICENSE (GPL-3.0)
- [x] CHANGELOG for the public v6.5 (approved)
- [x] Repo public (Dec 13): v6.5 Release, history squashed into one commit, old Actions runs deleted (_debug/ct-clean)

- [x] Auto-close the KSU/Magisk Action window (after 2 s, option in Settings → Action button)
- [x] Tiles app was reinstalled on every manager install (dropped tiles from Quick Settings) - now only when it changes
- [x] ⧉ Module faster: buffered output + fast compression - 27 MB mod 26 s → 6.2 s on the phone

- [x] Manager Action: turns on the last used mod (with its overlays) / back to stock
- [x] ✕ Remove also for installed camtoggle modules (no reboot)
- [x] Manager line in the KSU list updated right after each switch
- [x] GitHub Actions build (like Klipp/Rawr): ct-key.bat (once), ct-send.bat, ct-build.bat
- [x] Tiles updated after switches made outside the tiles (Action, WebUI) - tiles app v21, small delay
- [ ] KSU Next module list shows the new manager status only after a pull-to-refresh (KSU Next does not reload the list by itself)
- [x] Tiles app reinstalled only when its version (tiles/version.txt) changes
- [x] install.ps1: build and install from the PC over adb

- [x] WebUI opens faster: mods list and device line drawn at once from the last list, then refreshed; `list` builds its JSON in one awk pass instead of one awk per field (same output, checked on a test tree)
- [x] Converted modules named "camtoggle // name" (grouped in the root manager's list) and with the manager's banner

- [x] New mod / overlay (import, ⧉ Module install) gets a tile by itself; a tile of a module replaced by its pack / camtoggle module switches the new one
- [x] Tiles: One per mod renamed ⟳ Rebuild, asks for a second tap
- [x] Quick scan: ⇩ Import all new (2+ NEW zips), alphabetical order, two taps
- [x] Tile icons: 13 more (ISZ, tele, MP for fullres, lens, aperture, sensor, RAW, HDR, LOG, film, night, sun, person), picker row, change shown at once - tiles app v22
- [x] Haptics (Settings → Haptics, on by default): click on WebUI taps (on touch down, straight to the vibrator), buzz at the end of a switch (long if it fails), Action button too
- [x] New tiles go straight into the quick settings grid (root: secure setting sysui_qs_tiles, after the other camtoggle tiles) - waits 1 s after pm enable (SystemUI rewrote the list at once), checks and writes again

- [x] Home screen widget (tiles app v26): one cell per quick settings tile, tap = on/off with the tiles' pill, STOCK, title opens the WebUI, + Import / Tiles / Sensor open it on that page (ctm.sh webui / starttab; the root manager's package is remembered when the WebUI opens)

- [x] Each tile: QS+W / QS / W - quick settings and widget, quick settings only, widget only (tilewhere; tile_sync enables Tk per slot); label paints before the root call (the bridge blocks the page)

- [x] WebUI: long-press a button = short explanation (TIPS), no text selection; Help updated (long-press, camtoggle // modules, manager Action button, tiles/widget, reopen)

- [x] Reopen the camera app after a switch if it was in front (Settings → Camera restart → Reopen the camera, on by default; engine v13). Front app now also from mFocusedApp (logged); the reopen script had a quoting bug (never ran); 1st real reopen came 1 s after the restart, now waits for the provider to be stable 1.5 s

- [x] Reopen also other camera apps the restart closes (GCam & co.: front app whose process is gone, or no longer in front, once the camera is back - GCam ends its screen but keeps its process), mods and sensor modes; engine v15

- [x] Up to 50 tiles (T1..T50, TMAX=50; tiles app v27)
- [x] Files: switch single files of a mod / overlay off (files.off, ctm fileset; engine 16)
- [x] Files: delete files not on this ROM from the warning button (ctm delmissing; engine 17)
- [x] Files: delete single files (ctm filedel) - works
- [x] The ask after an import (✕ Delete N file(s) not on this ROM) shows up (seen in the screenshots)
- [x] README screenshots: retaken (the first set was corrupted by PowerShell ">"; ct-shots now uses screencap + adb pull)

## Ideas
- [x] ⧉ Module also in Browse storage
- [x] Licence: GPL-3.0

camtoggle - mod manager  -  by Paulo
Telegram: t.me/XiaomiUltraCam
=====================================================================

Switch camera mods ON / OFF without rebooting. Mods are bind-mounted
over the phone's camera files, so OFF is always the untouched stock
camera. Built for Xiaomi phones (tested on the Xiaomi 17 Ultra, nezha).


REQUIREMENTS
---------------------------------------------------------------------
Root, one of:
  - KernelSU / KernelSU Next / SukiSU / APatch  -> WebUI from the module
    list (open the module, tap WebUI). KernelSU Next: long-press the module
    in the list -> Create WebUI / Action Shortcut on the home screen.
  - Magisk 28+  -> the module's action button works out of the box.
    For the WebUI install MMRL, WebUI X or KsuWebUI.

Phone:
  - Android 11 or newer with an up-to-date Android System WebView
    (Play Store) - the WebUI needs a recent Chromium.
  - Standard Android shell tools (toybox: stat, nsenter, xargs, od,
    pgrep). Every stock Android 11+ ROM has them.
  - Mods made for YOUR device and ROM. camtoggle only swaps files: it
    cannot fix a mod built for another phone.

Storage:
  - Imported mods and overlays are stored unpacked (a 13 MB zip can take
    160+ MB), in /data/adb/camtoggle. Keep free space for them.


INSTALL
---------------------------------------------------------------------
1. Install camtoggle-manager_vX.Y.zip in your root manager. KernelSU Next:
   live at once, no reboot. Other root managers: reboot if asked.
2. Open the module's WebUI.
3. If the same mod is installed as a normal module, it is disabled when
   you import it here (it would mount the same files at boot).


USING IT
---------------------------------------------------------------------
MODS      - switch a mod on / off, see its files, add overlays.
            Only one mod is ON at a time. The camera restarts on its own.
IMPORT    - import a zip from your mods folders (Quick scan) or from any
            folder (Browse storage). Accepted:
              * _camtoggle.zip mods
              * original Magisk / KernelSU camera mods that only replace
                files (root/ or system/ folders) - converted here
              * zips with loose camera files (.bin / .so / .json / .xml),
                matched to the phone by file name
            "+ As overlay" puts a zip's files on top of a mod you choose.
            A zip with the id of a mod already imported asks: Update
            (replace it) or Keep both (a new mod named after the zip).
            Tap the pencil next to a name to rename a mod or overlay.
SENSOR    - (Xiaomi 17 Ultra / 15 Ultra) sensor modes: DCG, DAG, in-sensor
            zoom, 120fps. One at a time, never with a mod: a sensor mode
            turns the mods off (stock files), a mod puts the sensor mode
            back to auto (a mode marked + MODS in the SENSOR tab stays on
            top of the mod instead). Gone after a reboot. The list is
            sensor_modes.txt.
TILES     - Settings → Quick settings tiles: a mod for each of 4 tiles, plus
            "Camera stock". Open the "camtoggle tiles" app once to give it
            root (KernelSU: enable it in Superuser), then add the tiles in
            quick settings → edit.
SETTINGS  - theme, mods folders, camera restart mode (Camera only keeps a
            screen recording going), stability check, Ofilm / Semco
            adaptation, log.
The ? button in the WebUI explains every option.

Action button (no WebUI): turns the last mod used ON, or back to stock when a mod is ON.


WHAT IT CANNOT DO
---------------------------------------------------------------------
  - Add files that do not exist on the ROM (bind mounts only replace).
  - Run a mod's own scripts (service.sh, post-fs-data.sh, customize.sh),
    zygisk libraries, early-mount files or sepolicy rules.
    Mods that rely on them are imported with a warning.
  - .replace folders, symlinks and file deletions.


SAFETY
---------------------------------------------------------------------
  - If the camera keeps crashing right after a mod with libraries (.so)
    is turned on, the mod is turned off on its own (stability check).
  - Mods that replace HAL libraries (lib64/hw) start OFF after every
    reboot unless you set "Boot: auto".
  - Something wrong? Tap STOCK, or disable the camtoggle module in the
    root manager: every mod is unmounted (at the latest on reboot).


FILES
---------------------------------------------------------------------
/data/adb/camtoggle/packs      imported mods
/data/adb/camtoggle/overlays   overlays, per mod
/data/adb/camtoggle/settings.conf
/data/local/tmp/camtoggle.log  log (64 KB, rotated)

Uninstall: remove the module in the root manager and reboot. Imported
mods stay in /data/adb/camtoggle (reinstalling brings them back);
delete that folder to remove them too.

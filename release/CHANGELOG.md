# camtoggle - changelog

## v6.7
- New: mods that bring a library of their own, one the ROM does not have, now work without a reboot. The library is added while the mod is on and taken out when it goes off. Needs the NoMount module by maxsteeel, which is only for KernelSU and APatch (tested with v2.4.0 on the Xiaomi 17 Ultra, KernelSU Next); without it such a mod is not turned on, and the reason is shown
- The same for a settings file whose path is in a camera library, e.g. /vendor/etc/camera/camxoverridesettings.txt. Without NoMount it is skipped
- These files are marked NEW in Files, and the mod shows how many it has (e.g. "+1 NEW")
- Any other file that is not on the ROM is still skipped, with a warning. Delete only removes those
- After a reboot these mods start OFF, unless Boot is set to auto
- Fixed: .txt files such as camxoverridesettings.txt were left out of overlays and of zips with loose files

## v6.6
- New: Apps without mods (Settings). Choose the camera apps that should never run with a mod, e.g. one you are testing. If one of them opens the camera while a mod is on, the mod is turned off, the camera restarts and the app opens again (about 7 s on the Xiaomi 17 Ultra). The mod stays off until you turn it on. Sensor modes are not changed
- Fixed: after reordering the tiles, a tile could keep the icon of the mod that was in that place before
- Fixed: camera apps with more than one launcher icon (e.g. Rawr) did not open again after a switch, an empty "Complete action using" window showed up instead

## v6.5.3
- Mods that replace a system library used inside the camera app now work without a reboot. While such a mod is ON, camera apps open about 1 s slower, and LSPosed modules that change the camera app may not work in it. Tested on the Xiaomi camera, MotionCam and Rawr
- Fixed: removing mods could empty the tiles list, so the tiles disappeared from Settings and quick settings
- Rebuild (Settings → Quick settings tiles) also puts the tiles back in the quick settings grid and keeps the sensor mode tiles
- The import screen stays open when there are warnings, so you can read them; they are also saved in the log
- Clearer import warnings for system libraries: no more reboot notice for mods that do not need one
- Fixed: with more than one mods folder set, an error showed up in the log on each switch
- Help: how to add home screen shortcuts

## v6.5.2
- After an update installed from KernelSU Next, its install screen closes by itself (Settings → Action button → Close the action window)
- The manager is now named "camtoggle - mod manager": KernelSU Next saves its updates as "camtoggle - mod manager-<version>.zip" in Download (the "//" in the old name made it a "camtoggle" folder)

## v6.5.1
- Test release for the update notice in the root manager - no other changes

## v6.5 - first public release

### Import
- Three kinds of zip: camtoggle mods, original Magisk / KernelSU camera mods (converted on the phone) and zips with loose camera files (matched to the phone by name)
- Import all new zips at once, in alphabetical order
- A mod keeps the name and id of its module.prop; when that id is already used by a mod from another zip, shared by several zips or a generic one (example, module...), it gets its name and id from the zip's file name instead. Zips with loose files are named after the zip
- Files that are not on this ROM can be deleted from the mod: you are asked after an import, or use ✕ Delete on the mod

### Files
- Switch single files of a mod or overlay off, or delete them

### Root manager
- ⧉ Module turns any mod into a "camtoggle // name" module for KernelSU / Magisk, with the camtoggle banner: its Action button switches it ON / OFF. Saved in /sdcard/camtoggle/converted, optionally installed at once
- The camtoggle manager's Action button turns the last mod used ON, or goes back to stock; its window closes by itself 2 s after the switch (Settings → Action button)
- Hot install on KernelSU: the manager's first install and its updates go live without a reboot

### Camera
- The camera app that was open (Xiaomi camera, MotionCam, GCam...) opens again after a switch (Settings → Reopen the camera)

### Tiles and widget
- Up to 50 tiles; each new mod or overlay gets one when it is imported, placed straight in the quick settings grid
- Pick an icon for each tile, drag to reorder, show it in quick settings, on the widget or both
- Home screen widget with the same tiles, a STOCK button and shortcuts to the WebUI
- The tiles app is only reinstalled when it changes (a reinstall could drop quick settings tiles)

### WebUI
- Faster start, SENSOR tab shows up at once
- Long-press on any button for a short explanation, updated Help
- Haptics on taps and at the end of a switch

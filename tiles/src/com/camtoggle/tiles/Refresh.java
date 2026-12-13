package com.camtoggle.tiles;

import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.service.quicksettings.TileService;

/* The manager sends the tiles' new state here after a switch made outside the tiles (action button, WebUI, a module's
 * action): the tiles on screen are redrawn at once and the others asked to refresh, so opening quick settings no longer
 * shows the old state first. Sent by common.sh (tiles_push) as an explicit broadcast: am broadcast -n .../.Refresh --es stat "..." */
public class Refresh extends BroadcastReceiver {
    @Override public void onReceive(Context c, Intent i) {
        String o = i.getStringExtra("stat");
        if (o == null || o.isEmpty()) return;
        Base.store(o);
        Base.redrawAll(o);
        Widget.refresh(c);   // the home screen widget too
        for (int k = 0; k < Base.ALL.length; k++) {
            try { TileService.requestListeningState(c, new ComponentName(c, "com.camtoggle.tiles.T" + k)); } catch (Throwable t) { }
        }
    }
}

package com.camtoggle.tiles;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

/* Home screen widget: one cell per quick settings tile (the same mods, sensor modes, order and icons, set in the
 * manager's Settings → Quick settings tiles). A tap does what the tile does (Base.tap: the pill), STOCK turns every mod
 * off, the title opens the manager's WebUI and + Import / Tiles / Sensor open it on that page (ctm.sh webui).
 * Kept up to date by Refresh (state pushed by the manager after every switch). The build has no R class: ids by name. */
public class Widget extends AppWidgetProvider {
    static final String TAP = "com.camtoggle.tiles.W_TAP", OPEN = "com.camtoggle.tiles.W_OPEN";
    static volatile boolean busy;
    static final android.os.Handler UI = new android.os.Handler(android.os.Looper.getMainLooper());

    static int id(Context c, String type, String name) { return c.getResources().getIdentifier(name, type, c.getPackageName()); }

    static PendingIntent pi(Context c, Intent i, int req, boolean mutable) {
        // FLAG_MUTABLE (0x02000000) for the grid's template (each cell fills in its slot), FLAG_IMMUTABLE (0x04000000) else
        return PendingIntent.getBroadcast(c, req, i, PendingIntent.FLAG_UPDATE_CURRENT | (mutable ? 0x02000000 : 0x04000000));
    }

    static Intent open(Context c, String tab) { return new Intent(c, Widget.class).setAction(OPEN).putExtra("tab", tab); }

    /* status line: the mod that is on (slot 0's line in tilestat: "0 off <mod>" while a mod is on) */
    static String onName(String o) {
        if (o == null) return "";
        for (String l : o.split("\n")) {
            String[] f = l.split("\t", -1);
            if (f.length >= 3 && f[0].equals("0")) return f[1].equals("off") ? "● " + f[2] : "STOCK";
        }
        return "";
    }

    static RemoteViews views(Context c, String status) {
        RemoteViews v = new RemoteViews(c.getPackageName(), id(c, "layout", "widget"));
        int grid = id(c, "id", "wgrid");
        v.setRemoteAdapter(grid, new Intent(c, WidgetService.class));
        v.setEmptyView(grid, id(c, "id", "wempty"));
        v.setPendingIntentTemplate(grid, pi(c, new Intent(c, Widget.class).setAction(TAP), 1, true));
        v.setOnClickPendingIntent(id(c, "id", "wstock"), pi(c, new Intent(c, Widget.class).setAction(TAP).putExtra("slot", 0), 2, false));
        v.setOnClickPendingIntent(id(c, "id", "wtitle"), pi(c, open(c, "mods"), 3, false));
        v.setOnClickPendingIntent(id(c, "id", "wimp"), pi(c, open(c, "import"), 4, false));
        v.setOnClickPendingIntent(id(c, "id", "wtiles"), pi(c, open(c, "tiles"), 5, false));
        v.setOnClickPendingIntent(id(c, "id", "wsens"), pi(c, open(c, "sensor"), 6, false));
        String s = status != null ? status : onName(Base.last);
        v.setTextViewText(id(c, "id", "wstat"), s);
        v.setTextColor(id(c, "id", "wstat"), status != null ? 0xFFFFC857 : s.equals("STOCK") ? 0xFFAAAAAA : 0xFF39FF88);
        return v;
    }

    /* only the status line, as a partial update: replacing the whole widget again (adapter included) after a switch
       did not reach the screen on HyperOS - the line stayed on "switching…" while the cells were right */
    static void status(Context c, String s) {
        try {
            AppWidgetManager m = AppWidgetManager.getInstance(c);
            int[] ids = m.getAppWidgetIds(new ComponentName(c, Widget.class));
            if (ids == null || ids.length == 0) return;
            String t = s != null ? s : onName(Base.last);
            RemoteViews v = new RemoteViews(c.getPackageName(), id(c, "layout", "widget"));
            v.setTextViewText(id(c, "id", "wstat"), t);
            v.setTextColor(id(c, "id", "wstat"), s != null ? 0xFFFFC857 : t.equals("STOCK") ? 0xFFAAAAAA : 0xFF39FF88);
            m.partiallyUpdateAppWidget(ids, v);
        } catch (Throwable e) { android.util.Log.w("camtoggle", "widget status", e); }
    }

    /* after a switch (here, a tile, the WebUI or the action button): status line + cells */
    static void refresh(Context c) {
        status(c, null);
        try {
            AppWidgetManager m = AppWidgetManager.getInstance(c);
            int[] ids = m.getAppWidgetIds(new ComponentName(c, Widget.class));
            if (ids != null && ids.length > 0) m.notifyAppWidgetViewDataChanged(ids, id(c, "id", "wgrid"));
        } catch (Throwable e) { android.util.Log.w("camtoggle", "widget cells", e); }
    }

    @Override public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
        for (int w : ids) m.updateAppWidget(w, views(c, null));
        m.notifyAppWidgetViewDataChanged(ids, id(c, "id", "wgrid"));
    }

    @Override public void onReceive(final Context ctx, Intent i) {
        super.onReceive(ctx, i);
        final Context c = ctx.getApplicationContext();
        String a = i.getAction();
        if (TAP.equals(a)) {
            final int slot = i.getIntExtra("slot", -1);
            if (slot < 0 || busy || Base.busy) return;
            busy = true; Base.busy = true; status(c, "switching…");
            final PendingResult pr = goAsync();
            // the same switch as a tile tap: the pill on top of the screen, in the manager's theme colors
            Base.tap(c, slot, UI, new Runnable() { public void run() { busy = false; pr.finish(); } });
        } else if (OPEN.equals(a)) {
            final String tab = i.getStringExtra("tab");
            final PendingResult pr = goAsync();
            new Thread(new Runnable() { public void run() {
                try { Base.su(Base.CTM + " webui " + (tab == null ? "mods" : tab)); } finally { pr.finish(); }
            } }).start();
        }
    }
}

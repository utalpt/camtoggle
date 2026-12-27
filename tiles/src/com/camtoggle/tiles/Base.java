package com.camtoggle.tiles;

import android.content.ComponentName;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import java.io.BufferedReader;
import java.io.InputStreamReader;

/* One tile = one slot. Slots 1-4 get a mod in the manager's Settings → Tiles; slot 0 = back to stock.
   Everything goes through the manager's backend (ctm.sh) with root, like the WebUI. */
public abstract class Base extends TileService {
    static final String CTM = "sh /data/adb/modules/camtoggle-manager/ctm.sh";
    static final Class<?>[] ALL = { T0.class, T1.class, T2.class, T3.class, T4.class, T5.class, T6.class, T7.class, T8.class, T9.class, T10.class, T11.class, T12.class, T13.class, T14.class, T15.class, T16.class, T17.class, T18.class, T19.class, T20.class, T21.class, T22.class, T23.class, T24.class, T25.class, T26.class, T27.class, T28.class, T29.class, T30.class, T31.class, T32.class, T33.class, T34.class, T35.class, T36.class, T37.class, T38.class, T39.class, T40.class, T41.class, T42.class, T43.class, T44.class, T45.class, T46.class, T47.class, T48.class, T49.class, T50.class };
    static volatile boolean busy;
    static volatile String last;           // last tilestat output, drawn at once while a fresh one loads
    final Handler ui = new Handler(Looper.getMainLooper());
    boolean set;                           // this slot has a mod / overlay
    boolean on;

    abstract int slot();

    static volatile int rc;                // exit code of the last su() call
    static String su(String cmd) {
        try {
            Process p = Runtime.getRuntime().exec(new String[] { "su", "-c", cmd });
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
            StringBuilder b = new StringBuilder(); String l;
            while ((l = r.readLine()) != null) b.append(l).append('\n');
            rc = p.waitFor();
            String o = rc == 0 || b.length() > 0 ? b.toString() : null;
            if (o != null) for (String x : o.split("\n")) { if (x.startsWith("T\t")) Hud.theme = x.split("\t", -1); if (x.startsWith("O\t")) Hud.opacity(x); if (x.startsWith("W\t")) Hud.width(x); }
            return o;
        } catch (Exception e) { rc = -1; return null; }
    }

    /* this slot's line in a tilestat output: { slot, state, name, detail } or null */
    String[] slotLine(String o) { return slotLine(o, slot()); }
    static String[] slotLine(String o, int slot) {
        if (o == null) return null;
        for (String l : o.split("\n")) { String[] f = l.split("\t", -1); if (f.length >= 4 && f[0].equals(String.valueOf(slot))) return f; }
        return null;
    }

    interface Line { void line(String l); }

    /* like su(), but hands each output line to cb as it comes */
    static String suLive(String cmd, Line cb) {
        try {
            Process p = Runtime.getRuntime().exec(new String[] { "su", "-c", cmd });
            BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()));
            StringBuilder b = new StringBuilder(); String l;
            while ((l = r.readLine()) != null) { b.append(l).append('\n'); if (cb != null) cb.line(l); }
            rc = p.waitFor(); return b.toString();
        } catch (Exception e) { rc = -1; return null; }
    }

    static boolean canDraw(Context c) { try { return android.provider.Settings.canDrawOverlays(c); } catch (Throwable e) { return false; } }

    static volatile boolean fetching;
    static volatile long lastAt;           // when "last" was read: a fresh one is drawn without asking root again

    static void store(String o) { if (o != null) { last = o; lastAt = SystemClock.elapsedRealtime(); } }

    /* tiles on screen now (between start / stop listening): redrawn directly after a switch. requestListeningState()
       only works for "active" tiles, so the other labels stayed old until the panel was opened again */
    static final java.util.Set<Base> live = java.util.Collections.synchronizedSet(new java.util.HashSet<Base>());
    static void redrawAll(final String o) {
        Base[] all; synchronized (live) { all = live.toArray(new Base[0]); }
        for (final Base b : all) b.ui.post(new Runnable() { public void run() { b.draw(o); } });
    }

    @Override public void onStopListening() { live.remove(this); }

    @Override public void onStartListening() {
        live.add(this);
        if (last != null) draw(last);
        if (busy || fetching || SystemClock.elapsedRealtime() - lastAt < 4000) return;   // known already, or being read
        fetching = true;   // one root call for all the tiles: the others are redrawn when it is back
        new Thread(new Runnable() { public void run() {
            final String o = su(CTM + " tilestat");
            store(o); fetching = false;
            redrawAll(o);
        } }).start();
    }

    @Override public void onClick() {
        if (busy) return;
        if (slot() > 0 && !set) return;
        if (slot() == 0 && on) return;     // already stock
        busy = true; set(Tile.STATE_UNAVAILABLE, null, "switching…");
        tap(getApplicationContext(), slot(), ui, null);
    }

    /* a switch with the pill (or the manager's notifications without it): what a tile tap does, also used by the
       home screen widget. Runs on its own thread; "after" runs when it is over. busy must be set by the caller. */
    static void tap(final Context ctx, final int slot, final Handler ui, final Runnable after) {
        final Hud hud = new Hud(ctx);
        final boolean night = (ctx.getResources().getConfiguration().uiMode & 0x30) == 0x20;
        new Thread(new Runnable() { public void run() {
            // the pill replaces the notifications; root grants the permission once if needed
            if (!canDraw(ctx)) su("appops set com.camtoggle.tiles SYSTEM_ALERT_WINDOW allow");
            final boolean pill = canDraw(ctx);
            // one root call: tilego prints this tile's state + theme, "@go", the progress, "@end" and the new state
            final StringBuilder head = new StringBuilder(), tail = new StringBuilder();
            final boolean[] phase = { false, false };   // after @go, after @end
            Line cb = new Line() { public void line(String l) {
                if (phase[1]) { tail.append(l).append('\n'); return; }
                if (l.equals("@end")) { phase[1] = true; return; }
                if (phase[0]) { if (pill) hud.line(l); return; }
                if (!l.equals("@go")) { head.append(l).append('\n'); return; }
                phase[0] = true;
                String h = head.toString(); String[] f = slotLine(h, slot), z = null, tl = null, td = null;
                for (String x : h.split("\n")) {
                    if (x.startsWith("0\t")) z = x.split("\t", -1);
                    if (x.startsWith("T\t")) td = x.split("\t", -1);
                    if (x.startsWith("TL\t")) tl = x.split("\t", -1);
                    if (x.startsWith("O\t")) Hud.opacity(x);
                    if (x.startsWith("W\t")) Hud.width(x);
                }
                if (td != null) Hud.theme = !night && tl != null ? tl : td;
                final String prev = z != null && z.length > 2 && z[1].equals("off") ? z[2] : null;
                final boolean isOn = f != null && f[1].equals("on");
                final boolean ov = f != null && f.length > 3 && f[3].startsWith("+");
                final boolean sens = f != null && f.length > 3 && f[3].equals("sensor");   // a sensor mode tile
                final String base = ov ? f[3].substring(2) : null;
                final String mod = slot == 0 ? "Stock camera" : f != null ? f[2] : "camtoggle " + slot;
                final String verb = slot == 0 ? "ALL MODS OFF" : sens ? (isOn ? "SENSOR MODE OFF" : "SENSOR MODE")
                    : (isOn ? "UNLOADING" : "LOADING") + (ov ? " OVERLAY" : "");
                final String first = sens ? (isOn ? "back to auto" : "on top of " + (prev != null ? prev : "stock"))
                    : ov ? "on top of " + base : prev != null && slot > 0 && !isOn ? "after " + prev : "starting";
                final String[] maybe = { first, prev != null ? "turning off " + prev : null, prev != null ? "unmounting " + prev : null,
                    "unmounting " + mod, base != null ? "turning on " + base + " first" : null, "restarting camera + codecs",
                    "checking camera stability", "999 files live", "stock camera files", base != null ? "back to " + base : null,
                    sens ? "more RAW streams (55)" : null, sens ? "sensor mode: auto" : null };
                hud.ov = ov; hud.base = base; hud.sens = sens;
                if (pill) ui.post(new Runnable() { public void run() { hud.show(verb, mod, first, maybe); } });
            } };
            suLive((pill ? "CT_QUIET=1 CT_PROG=1 " : "") + CTM + " tilego " + slot, cb);
            final int r = rc;
            final String o = tail.length() > 0 ? tail.toString() : su(CTM + " tilestat");
            store(o);
            String[] g = slotLine(o, slot);
            boolean now = g != null && g[1].equals("on");
            if (pill) hud.finish(r != 0 ? -1 : now ? 1 : 0, r != 0 ? "FAILED" : slot == 0 ? "STOCK CAMERA" : now ? "ON" : "OFF",
                r != 0 ? (hud.err != null ? hud.err : "see the manager's log")
                       : hud.sens ? (now ? "sensor mode set" : "sensor mode: auto")
                       : now && hud.files >= 0 ? hud.files + " files live" : hud.ov ? "back to " + hud.base : "stock camera files");
            busy = false;
            redrawAll(o);   // tiles on screen now; the others draw "last" when the panel opens
            Widget.refresh(ctx);   // and the home screen widget
            if (after != null) after.run();
        } }).start();
    }

    /* tilestat: one line per slot - slot<TAB>on|off|none<TAB>name<TAB>detail ("mod" or "+ base mod") ; slot 0 = on when nothing is on */
    void draw(String o) {
        if (busy) return;
        if (o == null) { set(Tile.STATE_UNAVAILABLE, slot() == 0 ? "Camera stock" : "camtoggle " + slot(), "no root - open the app"); return; }
        for (String l : o.split("\n")) {
            String[] f = l.split("\t", -1);
            if (f.length < 4 || !f[0].equals(String.valueOf(slot()))) continue;
            on = f[1].equals("on"); set = !f[1].equals("none");
            if (!set) { set(Tile.STATE_UNAVAILABLE, "Tile " + slot() + " · not set", "set it in the manager"); return; }
            icon(f.length > 4 ? f[4] : "");
            if (slot() == 0) set(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE, "Camera stock", on ? "active" : f[2]);
            else set(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE, f[2], f[3].startsWith("+") ? f[3] + (on ? " · ON" : "") : (on ? "ON" : "OFF"));
            return;
        }
        set(Tile.STATE_UNAVAILABLE, "camtoggle " + slot(), "update the manager");
    }

    /* the icon picked for this tile's mod in the manager (Settings → Quick settings tiles): camera, crop, video;
       empty = the default camera */
    String iconName = null;   // null = not drawn yet: quick settings keeps the icon this slot had before (after a reorder, another mod's)
    void icon(String n) {
        if (n == null) n = "";
        if (n.equals(iconName)) return;
        Tile t = getQsTile(); if (t == null) return;
        iconName = n;
        int id = n.isEmpty() || n.equals("default") ? 0 : getResources().getIdentifier("ic_t_" + n, "drawable", getPackageName());
        if (id == 0) id = getResources().getIdentifier("ic_tile", "drawable", getPackageName());
        if (id != 0) t.setIcon(android.graphics.drawable.Icon.createWithResource(this, id));
    }

    void set(int state, String label, String sub) {
        Tile t = getQsTile(); if (t == null) return;
        t.setState(state);
        if (label != null) t.setLabel(label);
        try { Tile.class.getMethod("setSubtitle", CharSequence.class).invoke(t, sub); } catch (Exception e) { }   // Android 10+
        t.updateTile();
    }
}

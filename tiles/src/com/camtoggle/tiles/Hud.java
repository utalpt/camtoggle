package com.camtoggle.tiles;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Handler;
import android.text.TextUtils;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

/* The pill shown on top of the screen while a tile switches a mod, in the colors of the manager's theme.
   Theme line from tilestat: T<TAB>bg2<TAB>accent<TAB>on<TAB>off<TAB>fail<TAB>text<TAB>muted<TAB>neon(1|0) */
public class Hud {
    static String[] theme = { "T", "#0a0e20", "#00f0ff", "#39ff88", "#6f87a8", "#ff3b5c", "#d8f6ff", "#6f87a8", "1" };
    static int opacity = 92, widthPct = 0;
    static void width(String l) { try { widthPct = Math.max(0, Math.min(100, Integer.parseInt(l.substring(2).trim()))); } catch (Exception e) { } }   // background opacity in %, set in the manager (Settings → Quick settings tiles)
    static void opacity(String l) { try { opacity = Math.max(40, Math.min(100, Integer.parseInt(l.substring(2).trim()))); } catch (Exception e) { } }
    final Handler ui = new Handler(Looper.getMainLooper());
    final Context ctx; final WindowManager wm; final float dp;
    LinearLayout box; Spin spin; Bar bar; TextView top, name, step, time;
    long t0; volatile boolean done;

    static int col(int i) { try { return Color.parseColor(theme[i]); } catch (Exception e) { return Color.WHITE; } }
    static int alpha(int c, int a) { return (c & 0x00ffffff) | (a << 24); }

    Hud(Context c) { ctx = c.getApplicationContext(); wm = (WindowManager) ctx.getSystemService(Context.WINDOW_SERVICE); dp = ctx.getResources().getDisplayMetrics().density; }

    View stripe; GradientDrawable bgd;

    /* false when the app may not draw over other apps (the caller then falls back to notifications).
       Looks like a mod card of the manager: rounded rectangle, accent stripe on the left, the same fonts.
       Its width fits the longest text it may show (name and every progress line), within the screen. */
    boolean show(String verb, String mod, String first, String[] maybe) {
        try {
            LinearLayout card = new LinearLayout(ctx); card.setOrientation(LinearLayout.HORIZONTAL);
            bgd = new GradientDrawable(); bgd.setCornerRadius(12 * dp);
            bgd.setColor(alpha(col(1), Math.round(255 * opacity / 100f)));   // only the background: text stays solid
            bgd.setStroke((int) Math.max(1, dp), alpha(col(2), "1".equals(theme[8]) ? 0x66 : 0x30));
            card.setBackground(bgd); card.setClipToOutline(true);
            if (opacity >= 100) card.setElevation(12 * dp);   // a shadow shows through a see-through card: only when solid
            stripe = new View(ctx); stripe.setBackgroundColor(alpha(col(2), 0xCC));
            card.addView(stripe, new LinearLayout.LayoutParams((int) (4 * dp), LinearLayout.LayoutParams.MATCH_PARENT));
            box = new LinearLayout(ctx); box.setOrientation(LinearLayout.VERTICAL);
            box.setPadding((int) (14 * dp), (int) (11 * dp), (int) (14 * dp), (int) (10 * dp));
            card.addView(box, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
            LinearLayout row = new LinearLayout(ctx); row.setOrientation(LinearLayout.HORIZONTAL); row.setGravity(Gravity.CENTER_VERTICAL);
            spin = new Spin(ctx, col(2)); row.addView(spin, new LinearLayout.LayoutParams((int) (18 * dp), (int) (18 * dp)));
            LinearLayout txt = new LinearLayout(ctx); txt.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f);
            tl.leftMargin = (int) (12 * dp); tl.rightMargin = (int) (12 * dp);
            top = tv(10f, col(2), false); top.setLetterSpacing(0.3f); top.setText(verb);           // like .sub / .k labels
            name = tv(15.5f, col(6), true); name.setLetterSpacing(0.04f); name.setText(mod);        // like the card .name
            name.setSingleLine(true); name.setEllipsize(TextUtils.TruncateAt.END);
            step = tv(11f, col(7), false); step.setText(first);                                     // like the card .meta
            step.setSingleLine(true); step.setEllipsize(TextUtils.TruncateAt.END);
            txt.addView(top); txt.addView(name); txt.addView(step); row.addView(txt, tl);
            time = tv(11f, col(7), false); time.setText("0.0s"); time.setSingleLine(true); time.setGravity(Gravity.RIGHT);
            row.addView(time); box.addView(row);
            bar = new Bar(ctx, col(2), alpha(col(7), 0x40));
            LinearLayout.LayoutParams bl = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (3 * dp));
            bl.topMargin = (int) (9 * dp); box.addView(bar, bl);
            card.setOnClickListener(new View.OnClickListener() { public void onClick(View v) { hide(); } });

            float w = Math.max(name.getPaint().measureText(mod), top.getPaint().measureText(verb));
            for (String m : maybe) if (m != null) w = Math.max(w, step.getPaint().measureText(m));
            float timeW = time.getPaint().measureText("00.0s");
            time.setMinWidth((int) timeW);
            int width = (int) (w + timeW + (4 + 14 + 18 + 12 + 12 + 14 + 6) * dp);
            int sw = ctx.getResources().getDisplayMetrics().widthPixels;
            if (widthPct > 0) width = sw * widthPct / 100;   // fixed width set in the manager (0 = fit the text)
            width = Math.max((int) (230 * dp), Math.min(width, sw - (int) (24 * dp)));

            WindowManager.LayoutParams lp = new WindowManager.LayoutParams(width, WindowManager.LayoutParams.WRAP_CONTENT,
                2038 /* TYPE_APPLICATION_OVERLAY */,
                // touchable on purpose: Android caps a not-touchable overlay at 80% opacity (it looked see-through). Tap = hide
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT);
            lp.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL; lp.y = statusBar() + (int) (10 * dp);
            root = card; card.setAlpha(0f); card.setTranslationY(-24 * dp);
            wm.addView(card, lp);
            card.animate().alpha(1f).translationY(0).setDuration(220).start();
            t0 = SystemClock.elapsedRealtime(); tick();
            if (pText != null) { step.setText(pText); bar.stage(pAt, pCeil); }
            return true;
        } catch (Exception e) { box = null; root = null; return false; }
    }
    View root; String pText; float pAt, pCeil;

    /* one output line of the manager while it switches */
    int files = -1; String err; boolean ov, sens; String base;
    void line(String l) {
        if (l.startsWith("! ") && !l.startsWith("! skip")) { err = l.substring(2); return; }
        if (!l.startsWith("@")) return;
        String[] f = l.substring(1).split(" ", 2); String k = f[0], v = f.length > 1 ? f[1] : "";
        if (k.equals("off")) stage("turning off " + v, 0.10f, 0.25f);
        else if (k.equals("umount")) stage("unmounting " + v, 0.15f, 0.30f);
        else if (k.equals("mount")) { try { files = Integer.parseInt(v.trim()); } catch (Exception e) { } stage(v + " files mounted", 0.40f, 0.50f); }
        else if (k.equals("restart")) stage(v.equals("full") ? "restarting camera + codecs" : v.equals("camera") ? "restarting camera" : "files swapped", 0.50f, 0.72f);
        else if (k.equals("check")) stage("checking camera stability", 0.75f, 0.95f);
        else if (k.equals("raw")) stage("more RAW streams (" + v + ")", 0.25f, 0.45f);
        else if (k.equals("base")) stage("turning on " + v + " first", 0.12f, 0.30f);
    }

    /* a stage reported by the manager: the bar jumps to "at least" and then creeps toward "ceiling" until the next one */
    void stage(final String text, final float at, final float ceiling) {
        ui.post(new Runnable() { public void run() {
            if (done) return;
            if (box == null) { pText = text; pAt = at; pCeil = ceiling; return; }   // the pill is not up yet: applied by show()
            step.setText(text); bar.stage(at, ceiling);
        } });
    }

    /* state: 1 = on, 0 = off, -1 = failed */
    void finish(final int state, final String label, final String detail) {
        ui.post(new Runnable() { public void run() {
            if (box == null) return;
            done = true;
            float secs = (SystemClock.elapsedRealtime() - t0) / 1000f;
            int c = state == 1 ? col(3) : state == 0 ? col(4) : col(5);
            spin.dot(c); top.setTextColor(c); top.setText(label); bar.end(c);
            stripe.setBackgroundColor(c);
            if (state == 1) bgd.setStroke((int) Math.max(1, dp), alpha(c, 0x99));   // like a card that is ON
            step.setText(detail); time.setText(String.format("%.1fs", secs));
            ui.postDelayed(new Runnable() { public void run() { hide(); } }, state < 0 ? 4000 : 1900);
        } });
    }

    void hide() {
        if (root == null) return;
        final View b = root; root = null; box = null; done = true;
        b.animate().alpha(0f).translationY(-24 * dp).setDuration(260).withEndAction(new Runnable() { public void run() {
            try { wm.removeView(b); } catch (Exception e) { }
        } }).start();
    }

    void tick() {
        if (done || box == null) return;
        time.setText(String.format("%.1fs", (SystemClock.elapsedRealtime() - t0) / 1000f));
        ui.postDelayed(new Runnable() { public void run() { tick(); } }, 100);
    }

    TextView tv(float sp, int color, boolean bold) {
        TextView t = new TextView(ctx); t.setTextSize(sp); t.setTextColor(color);
        t.setTypeface(Typeface.create(Typeface.MONOSPACE, bold ? Typeface.BOLD : Typeface.NORMAL));
        return t;
    }

    int statusBar() {
        int id = ctx.getResources().getIdentifier("status_bar_height", "dimen", "android");
        return id > 0 ? ctx.getResources().getDimensionPixelSize(id) : (int) (28 * dp);
    }

    /* progress line: eases toward its target; the target creeps toward the stage ceiling (restart / check take a few s) */
    static class Bar extends View {
        final Paint fg = new Paint(Paint.ANTI_ALIAS_FLAG), bg = new Paint(Paint.ANTI_ALIAS_FLAG); final RectF r = new RectF();
        float shown = 0.03f, target = 0.06f, ceiling = 0.2f; boolean end;
        Bar(Context c, int color, int track) { super(c); fg.setColor(color); bg.setColor(track); }
        void stage(float at, float ceil) { target = Math.max(target, at); ceiling = Math.max(ceiling, ceil); invalidate(); }
        void end(int color) { end = true; target = 1f; fg.setColor(color); invalidate(); }
        @Override protected void onDraw(Canvas c) {
            float w = getWidth(), h = getHeight();
            r.set(0, 0, w, h); c.drawRoundRect(r, h / 2, h / 2, bg);
            if (!end && target < ceiling) target = Math.min(ceiling, target + 0.0016f);
            shown += (target - shown) * 0.12f;
            r.set(0, 0, Math.max(h, w * shown), h); c.drawRoundRect(r, h / 2, h / 2, fg);
            if (Math.abs(target - shown) > 0.002f || !end) postInvalidateOnAnimation();
        }
    }

    /* spinning arc while busy, a filled dot when done */
    static class Spin extends View {
        final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG); final RectF r = new RectF();
        float a; boolean dot;
        Spin(Context c, int color) { super(c); p.setColor(color); p.setStyle(Paint.Style.STROKE); p.setStrokeCap(Paint.Cap.ROUND); }
        void dot(int color) { dot = true; p.setColor(color); p.setStyle(Paint.Style.FILL); invalidate(); }
        @Override protected void onDraw(Canvas c) {
            float w = getWidth(), h = getHeight(), s = Math.min(w, h);
            if (dot) { c.drawCircle(w / 2, h / 2, s * 0.32f, p); return; }
            p.setStrokeWidth(s * 0.13f); float m = s * 0.12f;
            r.set(m, m, s - m, s - m); c.drawArc(r, a, 270, false, p);
            a = (a + 9) % 360; postInvalidateOnAnimation();
        }
    }
}

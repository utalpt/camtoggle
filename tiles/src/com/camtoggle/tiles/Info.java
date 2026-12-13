package com.camtoggle.tiles;

import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;

/* Opened once: asks for root (Magisk shows its prompt; KernelSU needs the app enabled in Superuser) and says what to do next. */
public class Info extends Activity {
    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        final TextView t = new TextView(this);
        int p = (int) (20 * getResources().getDisplayMetrics().density);
        t.setPadding(p, p, p, p); t.setTextSize(15);
        t.setText("Checking root…");
        setContentView(t);
        setTitle("camtoggle tiles");
        new Thread(new Runnable() { public void run() {
            final String o = Base.su(Base.CTM + " tilestat");
            runOnUiThread(new Runnable() { public void run() {
                if (o == null) t.setText("✕ No root yet.\n\nKernelSU: Superuser → enable \"camtoggle tiles\", then open this again.\nMagisk: allow the prompt.");
                else { Base.store(o); t.setText("✓ Root OK.\n\n1. Manager WebUI → Settings → Tiles: pick a mod for each tile.\n2. Quick settings → edit → add the camtoggle tiles.\n\nTap a tile to turn its mod on / off. \"Camera stock\" turns every mod off."); }
            } });
        } }).start();
    }
}

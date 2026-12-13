package com.camtoggle.tiles;

import android.content.Context;
import android.content.Intent;
import android.os.SystemClock;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;
import java.util.ArrayList;
import java.util.List;

/* The widget's cells: one per set tile slot, from the manager's tilestat (slot, on|off|none, name, detail, icon) */
public class WidgetService extends RemoteViewsService {
    @Override public RemoteViewsFactory onGetViewFactory(Intent i) { return new Cells(getApplicationContext()); }

    static class Cells implements RemoteViewsService.RemoteViewsFactory {
        final Context c; List<String[]> rows = new ArrayList<String[]>();
        Cells(Context c) { this.c = c; }

        public void onCreate() { }
        public void onDestroy() { }

        public void onDataSetChanged() {   // runs off the main thread: a root call is fine here
            String o = Base.last;
            if (o == null || (!Widget.busy && SystemClock.elapsedRealtime() - Base.lastAt > 4000)) {
                String n = Base.su(Base.CTM + " tilestat");
                if (n != null) { Base.store(n); o = n; }
            }
            List<String[]> r = new ArrayList<String[]>();
            if (o != null) for (String l : o.split("\n")) {
                String[] f = l.split("\t", -1);
                if (f.length < 4) continue;
                int s; try { s = Integer.parseInt(f[0]); } catch (Exception e) { continue; }
                if (s < 1 || f[1].equals("none")) continue;
                if (f.length > 5 && f[5].equals("qs")) continue;   // set to quick settings only (WebUI tiles list)
                r.add(f);
            }
            rows = r;
        }

        public int getCount() { return rows.size(); }

        public RemoteViews getViewAt(int pos) {
            RemoteViews v = new RemoteViews(c.getPackageName(), Widget.id(c, "layout", "w_item"));
            if (pos >= rows.size()) return v;
            String[] f = rows.get(pos);
            boolean on = f[1].equals("on");
            v.setTextViewText(Widget.id(c, "id", "wname"), f[2]);
            String n = f.length > 4 ? f[4] : "";
            int r = n.isEmpty() || n.equals("default") ? 0 : Widget.id(c, "drawable", "ic_t_" + n);
            if (r == 0) r = Widget.id(c, "drawable", "ic_tile");
            v.setImageViewResource(Widget.id(c, "id", "wic"), r);
            v.setInt(Widget.id(c, "id", "wic"), "setColorFilter", on ? 0xFF39FF88 : 0xFFD7D7D7);
            v.setInt(Widget.id(c, "id", "witem"), "setBackgroundResource", Widget.id(c, "drawable", on ? "w_item_on" : "w_item_off"));
            Intent fill = new Intent(); fill.putExtra("slot", Integer.parseInt(f[0]));
            v.setOnClickFillInIntent(Widget.id(c, "id", "witem"), fill);
            return v;
        }

        public RemoteViews getLoadingView() { return null; }
        public int getViewTypeCount() { return 1; }
        public long getItemId(int pos) { return pos; }
        public boolean hasStableIds() { return false; }
    }
}

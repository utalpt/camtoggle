package com.camtoggle.tiles;

import java.io.File;
import java.io.FileInputStream;
import java.io.BufferedOutputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.Arrays;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/* Zips a folder. The phone has no zip tool, so the manager (ctm.sh, mkzip) runs this class with app_process:
 *   CLASSPATH=tiles.apk app_process /system/bin com.camtoggle.tiles.Zip <folder> <out.zip>
 * Not used by the app itself. The "state" file of a module is left out (customize.sh sets it on install). */
public class Zip {
    public static void main(String[] a) {
        if (a.length != 2) { System.out.println("! usage: Zip <folder> <out.zip>"); System.exit(2); }
        File dir = new File(a[0]), out = new File(a[1]), tmp = new File(a[1] + ".part");
        if (!dir.isDirectory()) { System.out.println("! not a folder: " + a[0]); System.exit(2); }
        try {
            // buffered + fast compression: level 9 on unbuffered output took ~26 s for a 27 MB mod
            ZipOutputStream z = new ZipOutputStream(new BufferedOutputStream(new FileOutputStream(tmp), 1 << 20));
            z.setLevel(1);
            int n = add(z, dir, "");
            z.close();
            if (!tmp.renameTo(out)) { out.delete(); if (!tmp.renameTo(out)) throw new Exception("rename failed"); }
            System.out.println("- zipped " + n + " files");
        } catch (Throwable t) {
            tmp.delete();
            System.out.println("! zip failed: " + t);
            System.exit(1);
        }
    }

    static int add(ZipOutputStream z, File d, String rel) throws Exception {
        File[] l = d.listFiles(); if (l == null) return 0;
        Arrays.sort(l);
        int n = 0; byte[] b = new byte[65536];
        for (File f : l) {
            String name = rel + f.getName();
            if (f.isDirectory()) { z.putNextEntry(new ZipEntry(name + "/")); z.closeEntry(); n += add(z, f, name + "/"); continue; }
            if (rel.isEmpty() && f.getName().equals("state")) continue;
            ZipEntry e = new ZipEntry(name); e.setTime(f.lastModified());
            z.putNextEntry(e);
            InputStream in = new FileInputStream(f);   // read in 64 KB blocks
            try { int r; while ((r = in.read(b)) > 0) z.write(b, 0, r); } finally { in.close(); }
            z.closeEntry(); n++;
        }
        return n;
    }
}

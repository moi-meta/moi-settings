package test.prefs;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.HashSet;
import org.moi.scheme.MoiService;

// Only linked into the disposable integration app, never in the release ZIP.
public final class Seed implements MoiService {
    private Context app;
    public void attach(Activity activity, Channel sink) { app = activity.getApplicationContext(); }
    public void update(String text, boolean rtl) {}
    public void close() { app = null; }
    public void command(String name, byte[] input, Request reply) {
        Context owner = app;
        new Thread(() -> {
            SharedPreferences ui = owner.getSharedPreferences("reader", 0);
            SharedPreferences player = owner.getSharedPreferences("music", 0);
            if ("seed".equals(name) && !ui.contains("enabled")) {
                if (!ui.edit().putBoolean("enabled", false).putString("label", "سلام 🌱")
                        .putLong("large", Long.MIN_VALUE).putString("ignored", "do-not-export")
                        .putStringSet("tags", new HashSet<>(Arrays.asList("b", "a"))).commit()
                        || !player.edit().putInt("gain", 35).putFloat("ratio", 0.75f).commit()) {
                    reply.fail("fixture-write");
                    return;
                }
            }
            if (ui.getAll().size() == 5 && player.getAll().size() == 2 &&
                !ui.getBoolean("enabled", true) && "سلام 🌱".equals(ui.getString("label", "")) &&
                "do-not-export".equals(ui.getString("ignored", "")) &&
                ui.getStringSet("tags", null).equals(new HashSet<>(Arrays.asList("b", "a"))) &&
                ui.getLong("large", 0) == Long.MIN_VALUE && player.getInt("gain", -1) == 35 &&
                player.getFloat("ratio", 0) == 0.75f) reply.succeed(new byte[0]);
            else reply.fail("source-changed");
        }, "fixture").start();
    }
}

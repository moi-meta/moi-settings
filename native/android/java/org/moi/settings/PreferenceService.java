package org.moi.settings;

import android.app.Activity;
import android.content.Context;
import java.io.IOException;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import org.moi.scheme.MoiService;

public final class PreferenceService implements MoiService {
    private final ThreadPoolExecutor worker = new ThreadPoolExecutor(0, 1, 10, TimeUnit.SECONDS,
        new ArrayBlockingQueue<>(1), r -> new Thread(r, "moi-preferences"));
    private PreferenceReader.Source source;
    private Channel channel;
    private volatile Request pending;

    public void attach(Activity activity, Channel sink) {
        Context app = activity.getApplicationContext();
        open(name -> app.getSharedPreferences(name, Context.MODE_PRIVATE).getAll(), sink);
    }

    void open(PreferenceReader.Source reader, Channel sink) {
        source = reader;
        channel = sink;
    }

    public void update(String settings, boolean rtl) {
        channel.emit("ready", "");
    }

    public synchronized void command(String name, byte[] request, Request reply) {
        if (!"read".equals(name)) { reply.fail("unsupported"); return; }
        if (source == null) { reply.fail("closed"); return; }
        if (pending != null) { reply.fail("busy"); return; }
        pending = reply;
        PreferenceReader.Source reader = source;
        try {
            worker.execute(() -> read(reader, request, reply));
        } catch (RejectedExecutionException full) {
            pending = null;
            reply.fail("busy");
        }
    }

    private void read(PreferenceReader.Source reader, byte[] request, Request reply) {
        byte[] result = null;
        String error = null;
        try {
            result = PreferenceReader.read(request, reader, () -> pending == reply && reply.active());
        } catch (IOException bad) {
            error = bad.getMessage() == null ? "invalid" : bad.getMessage();
        } catch (RuntimeException unavailable) {
            // Never disclose a file name or raw value in an error.
            error = "unavailable";
        }
        synchronized (this) {
            if (pending != reply) return;
            pending = null;
        }
        if (!reply.active()) return;
        if (error != null) reply.fail(error);
        else if (result != null) reply.succeed(result);
    }

    public synchronized void cancel(long id) {
        if (pending != null && pending.id() == id) {
            pending = null;
            worker.getQueue().clear();
        }
    }

    public synchronized void close() {
        pending = null;
        source = null;
        channel = null;
        worker.shutdownNow();
    }
}

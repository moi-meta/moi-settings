package org.moi.settings;

import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;
import org.moi.scheme.MoiService;

public final class ReaderCheck {
    static void check(boolean ok) {
        if (!ok) throw new AssertionError();
    }
    static byte[] select(String... pairs) throws IOException {
        ByteArrayOutputStream data = new ByteArrayOutputStream();
        DataOutputStream out = new DataOutputStream(data);
        out.writeShort(pairs.length / 2);
        for (String part : pairs) {
            byte[] raw = part.getBytes("UTF-8");
            out.writeShort(raw.length);
            out.write(raw);
        }
        return data.toByteArray();
    }
    static void invalid(byte[] request, Map<String,?> prefs) throws Exception {
        try {
            PreferenceReader.read(request, file -> prefs, () -> true);
            throw new AssertionError("invalid input accepted");
        } catch (IOException expected) {}
    }
    static final class Reply implements MoiService.Request {
        final long id;
        final AtomicInteger calls = new AtomicInteger();
        final CompletableFuture<String> done = new CompletableFuture<>();
        Reply(long id) { this.id = id; }
        public long id() { return id; }
        public boolean active() { return true; }
        public boolean succeed(byte[] bytes) { return fail("ok"); }
        public boolean fail(String message) { calls.incrementAndGet(); return done.complete(message); }
        String result() throws Exception { return done.get(3, TimeUnit.SECONDS); }
    }

    public static void main(String[] args) throws Exception {
        byte[] valid = select("ui","night","ui","label","music","volume");
        AtomicInteger files = new AtomicInteger();
        byte[] data = PreferenceReader.read(valid, file -> {
            files.incrementAndGet();
            return Map.of("night",false,"label","سلام","ignored",new Object());
        }, () -> true);
        check(files.get() == 2);
        DataInputStream in = new DataInputStream(new ByteArrayInputStream(data));
        check(Arrays.equals(in.readNBytes(valid.length), valid));
        check(in.readByte() == 1 && in.readByte() == 5 && in.readInt() == 8);
        check("سلام".equals(new String(in.readNBytes(8),"UTF-8")));
        check(in.readByte() == 0 && in.available() == 0);
        check(PreferenceReader.read(valid, file -> {throw new AssertionError();}, () -> false) == null);
        for (int i = 0; i < valid.length; i++) invalid(Arrays.copyOf(valid,i), Map.of());
        invalid(Arrays.copyOf(valid,valid.length+1), Map.of());
        for (String name : List.of("", ".", "..", "a/b", "a\\b", "x\0y", "x".repeat(201)))
            invalid(select(name, "key"), Map.of());
        invalid(select("a","key","a","key"), Map.of());
        invalid(select("a",""), Map.of());
        invalid(new byte[]{0,1,0,1,-1,0,1,65}, Map.of());
        invalid(valid, Map.of("label","x".repeat(524288)));
        invalid(valid, Map.of("label",Float.NaN));
        invalid(valid, Map.of("label",Set.of(1)));
        invalid(valid, Map.of("label","\uD800"));
        List<String> lots = new ArrayList<>();
        for (int i = 0; i < 9; i++) Collections.addAll(lots,"f"+i,"k");
        invalid(select(lots.toArray(new String[0])), Map.of());
        for (boolean close : new boolean[]{false,true}) {
            PreferenceService service = new PreferenceService();
            CountDownLatch start = new CountDownLatch(1), go = new CountDownLatch(1);
            CountDownLatch finished = new CountDownLatch(1);
            Reply first = new Reply(1), second = new Reply(2), retry = new Reply(3);
            service.open(file -> {
                start.countDown();
                try {go.await(3,TimeUnit.SECONDS);} catch (InterruptedException stopped) {}
                finally {finished.countDown();}
                return Map.of();
            }, null);
            try {
                service.command("read",valid,first);
                check(start.await(3,TimeUnit.SECONDS));
                service.command("read",valid,second);
                check("busy".equals(second.result()));
                if (close) service.close(); else service.cancel(1);
                service.command("read",valid,retry);
                go.countDown();
                check(finished.await(3,TimeUnit.SECONDS));
                check((close ? "closed" : "ok").equals(retry.result()));
                check(first.calls.get()==0 && second.calls.get()==1 && retry.calls.get()==1);
            } finally { go.countDown(); service.close(); }
        }
        System.out.println("PASS preference reader, bounds, cancellation, retry and teardown");
    }
}

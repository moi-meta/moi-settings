package org.moi.settings;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

final class PreferenceReader {
    private static final int LIMIT = 512 * 1024;
    interface Source { Map<String, ?> read(String name); }
    interface Active { boolean get(); }

    // One snapshot per requested file. Never serialize unrequested values.
    static byte[] read(byte[] request, Source source, Active active) throws IOException {
        DataInputStream in = new DataInputStream(new ByteArrayInputStream(request));
        int count = in.readUnsignedShort();
        if (count == 0 || count > 128) throw new IOException("invalid");
        String[] files = new String[count], keys = new String[count];
        Map<String, Set<String>> selected = new HashMap<>();
        for (int i = 0; i < count; i++) {
            String name = files[i] = text(in, 200);
            if (name.equals(".") || name.equals("..") || name.contains("/") || name.contains("\\"))
                throw new IOException("invalid");
            keys[i] = text(in, 512);
            if (!selected.computeIfAbsent(name, k -> new HashSet<>()).add(keys[i]) || selected.size() > 8)
                throw new IOException("invalid");
        }
        if (in.available() != 0) throw new IOException("invalid");

        Object[] values = new Object[count];
        for (String file : selected.keySet()) {
            if (!active.get()) return null;
            Map<String, ?> snapshot = source.read(file);
            for (int i = 0; i < count; i++)
                if (files[i].equals(file)) values[i] = snapshot.get(keys[i]);
        }
        // Echo the selection so a reply can never be applied to a different
        // set or order of source keys. No app data is parsed as Scheme text.
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        DataOutputStream out = new DataOutputStream(bytes);
        out.write(request);
        for (Object value : values) {
            if (!active.get()) return null;
            if (value == null) out.writeByte(0);
            else if (value instanceof Boolean) out.writeByte((Boolean)value ? 2 : 1);
            else if (value instanceof Integer || value instanceof Long) {
                out.writeByte(3);
                out.writeLong(((Number)value).longValue());
            } else if (value instanceof Float && Float.isFinite((Float)value)) {
                out.writeByte(4);
                out.writeFloat((Float)value);
            } else if (value instanceof String) {
                out.writeByte(5);
                put(out, (String)value);
            } else if (value instanceof Set<?>) {
                Set<?> set = (Set<?>)value;
                if (set.size() > 4096) throw new IOException("too-large");
                List<String> sorted = new ArrayList<>(set.size());
                int remaining = LIMIT - out.size();
                for (Object item : set) {
                    if (!(item instanceof String)) throw new IOException("invalid-value");
                    remaining -= ((String)item).length() + 4;
                    if (remaining < 0) throw new IOException("too-large");
                    sorted.add((String)item);
                }
                Collections.sort(sorted);
                out.writeByte(6);
                out.writeShort(sorted.size());
                for (String item : sorted) put(out, item);
            } else throw new IOException("invalid-value");
            if (out.size() > LIMIT) throw new IOException("too-large");
        }
        return bytes.toByteArray();
    }

    private static String text(DataInputStream in, int max) throws IOException {
        int n = in.readUnsignedShort();
        if (n == 0 || n > max) throw new IOException("invalid");
        byte[] raw = new byte[n];
        in.readFully(raw);
        String value = new String(raw, StandardCharsets.UTF_8);
        if (value.indexOf(0) >= 0 || !Arrays.equals(raw, value.getBytes(StandardCharsets.UTF_8)))
            throw new IOException("invalid");
        return value;
    }

    private static void put(DataOutputStream out, String text) throws IOException {
        int left = LIMIT - out.size() - 4;
        if (text.length() > left) throw new IOException("too-large");
        byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > left) throw new IOException("too-large");
        if (!text.equals(new String(bytes, StandardCharsets.UTF_8))) throw new IOException("invalid-value");
        out.writeInt(bytes.length);
        out.write(bytes);
    }
}

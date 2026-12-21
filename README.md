# moi-settings

Use [moi-settings 0.2.0](https://github.com/moi-meta/moi-settings/tree/v0.2.0) with [moi 0.85](https://github.com/moi-meta/moi/blob/v0.85.0/docs/sdk-upgrades.md). The catalog also admits 1.0.0-rc.1, 1.0.0-rc.2 and stable 1.0.x. For an older SDK, keep [0.1.0](https://github.com/moi-meta/moi-settings/tree/v0.1.0) and its original pins.

Declare ordinary preferences once, track only the ones a view reads and persist a validated snapshot on a worker. For [moi](https://github.com/moi-meta/moi) 0.85.0 to 1.0.x. Install with `moi add moi-settings@0.2.0`. The library is portable Scheme. No native plugin or added permission.

The application snippets on `main` use [moi 0.85.0 syntax](https://github.com/moi-meta/moi/blob/v0.85.0/docs/language.md). For older SDKs, use the matching package tag.

```scheme
(import
  moi/files
  moi-settings:settings
  moi-settings/store:store)

(settings/defsettings Preferences
  [theme 'system (fn [x] (memq x '(light dark system)))]
  [volume 0.8 (fn [x] (and (real? x) (<= 0 x 1)))]
  [language "en"])

(def root (files/open-root "MyReader"))
(def prefs
  (let-values [[items origin] (store/restore Preferences root "preferences.scm")]
    (settings/open Preferences items)))

(defn choose-theme [value]
  (settings/set! prefs :theme value)
  (store/save :preferences Preferences root "preferences.scm" prefs))

(defn theme []
  (settings/get prefs :theme))
```

Return the save effect from update. Keep synchronous loads at startup or on a worker. Create the session on the UI thread. Call `settings/open` with just a schema for an in-memory session. Changes are immediate in memory. A failed write does not undo them. Handle the worker result, debounce rapid edits and flush pending work on shutdown. Each file needs its own effect key and a single writer.

## Data contract

- A row has a name, default and optional pure validator. The default runs once. Without a validator the default selects a boolean, string, symbol, finite real or proper list. A validator can accept several types. Nest plain lists at most 32 levels deep. Reads copy strings and lists. Unknown, missing and duplicate keys fail.
- `settings/defaults` and `settings/snapshot` return detached association lists. `settings/encode` writes `(moi-settings 1 ((theme . dark) ...))` with all fields. `settings/decode` reads exactly one datum. Use the main library alone in host tests.
- `settings/versioned` takes a schema, a positive revision and a function accepting an older revision and payload. Revision zero is an untagged legacy datum. Return the complete current association list or raise. Migration validates before use and writes only on the next explicit save. Never reuse a revision after a field change.
- `store/restore` returns the entries and one of `missing`, `current` or `previous`. Missing files use defaults. An invalid primary can recover from a valid backup. Unrecoverable damage or a newer primary raises without rewriting either file. Use session defaults and disable saving in this case. `store/save!` accepts a schema, root, filename and detached entries on a worker. The recoverable UTF-8 snapshot has a 1 MiB limit.

The file is local plaintext. Names and values may appear in debugging tools. Keep credentials in [moi-secure-storage](https://github.com/moi-meta/moi-secure-storage). Only read trusted application data. This format is unsuitable for untrusted imports, large records or multi-process synchronization.

Run `scheme --libdirs "src;../moi/scheme" --script tests/check.ss` on Windows (use a colon on Unix). From SDK 0.85.0 or later run `moi test --suite package-probe --source ../moi-settings` to exercise persistence in a release build. MIT licensed.

# moi-settings

Declare reactive preferences with defaults, validation, versioned migrations and backup recovery.

**0.4.0** for moi 2.0.0-beta.1 · [API reference](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0) · [Registry](https://moi-meta.github.io/moi-registry/?package=moi-settings@0.4.0) · [For moi 1.1](https://github.com/moi-meta/moi-settings/tree/v0.3.0)

Declare ordinary preferences once, track only the ones a view reads and persist a validated snapshot on a worker. For [moi](https://github.com/moi-meta/moi) 2.0.0-beta.1. Install with `moi add moi-settings@0.4.0`. The library is portable Scheme. No native plugin or added permission.

The application snippets on `main` use [moi 2.0.0-beta.1 syntax](https://github.com/moi-meta/moi/blob/v2.0.0-beta.1/docs/language.md). For older SDKs, use the matching package tag.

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

Run `scheme --libdirs "src;../moi/scheme" --script tests/check.ss` on Windows (use a colon on Unix). From SDK 2.0.0-beta.1 run `moi test --suite package-probe --source ../moi-settings` to exercise persistence in a release build. MIT licensed.

## Public API

Select a call for its parameters, return value, examples and source. For local help use `moi api list moi-settings`.

### `moi-settings`

`(import moi-settings:settings)`

| Call | Purpose |
| --- | --- |
| [`(settings/decode schema text)`<br>`(settings/decode schema text newer)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/decode) | Validate a serialized snapshot and migrate older data. Corrupt and future snapshots raise. The optional newer thunk runs before rejecting a newer revision so a recovery reader can abort. |
| [`(settings/defaults schema)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/defaults) | Copy each declared default in field order. |
| [`(settings/defsettings Name [field default validator?] ...)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/defsettings) | Declare non-secret preferences with one \[name default optional-validator\] per field. Defaults determine a broad type when no predicate is supplied. Names must be unique. |
| [`(settings/encode schema entries)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/encode) | Validate every key and value, then serialize a versioned settings snapshot. |
| [`(settings/get session key)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/get) | Read a field, tracking just that signal when computing a value. Lists and strings are copied. |
| [`(settings/open schema)`<br>`(settings/open schema entries)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/open) | Create per-field signals on the calling thread from defaults or a validated association list. No file I/O. |
| [`(settings/set! session key value)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/set!) | Check a key and update just its in-memory signal on the owning thread. Schedule a store/save effect separately. |
| [`(settings/snapshot session)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/snapshot) | Capture detached values on the session owner thread before scheduling worker I/O. |
| [`(settings/versioned schema revision migrate)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/versioned) | Attach a positive revision and a migration from any supported older revision. Version 0 represents untagged app data. |

### `moi-settings/store`

`(import moi-settings/store:store)`

| Call | Purpose |
| --- | --- |
| [`(store/restore schema root file)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/store/restore) | Read a non-secret preference file with validated backup recovery and migrations. Older SDKs cannot load newer revisions. |
| [`(store/save key schema root file session)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/store/save) | Snapshot a live settings session and serialize saves on a dedicated worker lane. Use a distinct key per file. |
| [`(store/save! schema root file entries)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-settings@0.4.0/store/save!) | Validate a detached association list and rotate a recoverable file on a worker. |

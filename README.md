# moi-settings

Declare reactive preferences with defaults, validation, versioned migrations and backup recovery.

**0.5.0** for moi 2.16.0 · [API reference](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0) · [Registry](https://moi-meta.github.io/moi-registry/?package=moi-settings@0.5.0) · [For moi 1.1](https://github.com/moi-meta/moi-settings/tree/v0.3.0)

Declare ordinary preferences once, track only the ones a view reads and persist a validated snapshot on a worker. For [moi](https://github.com/moi-meta/moi) 2.16.0. Install with `moi add moi-settings@0.5.0 --registry https://moi-meta.github.io/moi-registry/registry-sdk2.json`. The default store is portable Scheme. The Android reader is included automatically when you import `moi-settings/shared-preferences` on Android. No feature flags or new permissions are required. On an older 2.x SDK use [0.4.0](https://github.com/moi-meta/moi-settings/tree/v0.4.0).

The application snippets on `main` use [moi 2.16.0 syntax](https://github.com/moi-meta/moi/blob/v2.16.0/docs/language.md). For older SDKs, use the matching package tag.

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

Run `scheme --libdirs "src;../moi/scheme" --script tests/check.ss` on Windows (use a colon on Unix). From SDK 2.16.0 run `moi test --suite package-probe --source ../moi-settings` to exercise persistence in a release build. MIT licensed.

## Import Android SharedPreferences

Use the [complete startup example](examples/import/main.moi) when upgrading an existing Android installation. Keep the same app identity and storage sandbox. Import only the library and fields you need. The OS supplies the app's own [SharedPreferences](https://developer.android.com/reference/android/content/SharedPreferences). The reader has no API to edit, delete or enumerate files.

```scheme
(import
  moi-settings:prefs
  moi-settings/shared-preferences:legacy)

(prefs/defsettings Options
  [night? #f]
  [volume 0.8 (fn [n] (and (real? n) (<= 0 n 1)))])

(def selection
  (list
    (legacy/field "reader" "night" :night?)
    (legacy/field "music" "gain" :volume (fn [percent] (/ percent 100.0)))))
```

1. Call `store/restore` on a worker first. Use the existing entries for `current` or `previous`. Only attempt migration on Android when the origin is `missing`. On desktop the service returns its content unchanged and `read!` returns `#f`.
2. Wrap the waiting view in `(legacy/service :reader content)`. On its `ready` event call `(legacy/read! :reader selection)`. Keep it mounted and match the service key and returned request ID. Handle a rejected request (`#f`), failure, timeout or cancellation without saving defaults.
3. For a matching `done` reply, return `(legacy/import-once :migration Options root "settings.scm" selection bytes)` as an effect. On worker success the result is `(origin entries)`. Open the session on the UI thread. The effect validates on the settings lane and rechecks the destination under the writer lock.
4. Only a complete, validated snapshot marks success. A missing source key keeps its default. If every selected key is absent the result is `missing` and nothing is written. Invalid values fail the batch. Restore again after interruption. A completed write wins over any later retry. Removing both destination copies can allow import again.

| Android value | Imported value |
| --- | --- |
| Boolean | `#t` or `#f` |
| Int or Long | Exact integer, including signed 64-bit limits |
| Finite Float | Inexact real |
| String | String, never evaluated or interned |
| String set | List ordered by Java string comparison |

Use private names without paths or the added `.xml` extension. Select up to 128 distinct source and destination keys across eight files. File names allow 200 UTF-8 bytes and keys 512. The 512 KiB binary reply limit includes selection metadata. Each string set allows 4,096 entries. Android loads a snapshot per file. Only selected values cross into Scheme. Avoid concurrent writes by older code during migration. Do not select secrets.

Only one read can run per mount. The default timeout is ten seconds. Use `view/cancel-service-command!` for a pending read and `async/cancel` for the worker effect. Cancellation suppresses late results and cannot undo a completed write. Converters should be pure and may run on a worker.

For other sources, `settings/with-defaults` validates a partial association list. `store/import-once!` applies the same first-write rules to a detached list on a worker and returns two values, entries and origin. It never replaces a current or recoverable snapshot.

### Verification

Run the SDK's `moi test --suite settings-import --source ../moi-settings --target windows` or select `arm64-v8a` or `x86_64`. Add `--serial emulator-5588` with a dedicated moi emulator to check a real import, restart, source preservation and reader exclusion. [Protocol tests](tests/protocol.ss) cover malformed data, mapping, cancellation and ownership. [Android worker tests](tests/ReaderCheck.java) exercise bounded reads and late replies.

## Public API

Select a call for its parameters, return value, examples and source. For local help use `moi api list moi-settings`.

### `moi-settings`

`(import moi-settings:settings)`

| Call | Purpose |
| --- | --- |
| [`(settings/decode schema text)`<br>`(settings/decode schema text newer)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/decode) | Validate a serialized snapshot and migrate older data. Corrupt and future snapshots raise. The optional newer thunk runs before rejecting a newer revision so a recovery reader can abort. |
| [`(settings/defaults schema)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/defaults) | Copy each declared default in field order. |
| [`(settings/defsettings Name [field default validator?] ...)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/defsettings) | Declare non-secret preferences with one \[name default optional-validator\] per field. Defaults determine a broad type when no predicate is supplied. Names must be unique. |
| [`(settings/with-defaults schema entries)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/with-defaults) | Validate a partial association list, filling omitted fields in schema order. |
| [`(settings/encode schema entries)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/encode) | Validate every key and value, then serialize a versioned settings snapshot. |
| [`(settings/get session key)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/get) | Read a field, tracking just that signal when computing a value. Lists and strings are copied. |
| [`(settings/open schema)`<br>`(settings/open schema entries)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/open) | Create per-field signals on the calling thread from defaults or a validated association list. No file I/O. |
| [`(settings/set! session key value)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/set!) | Check a key and update just its in-memory signal on the owning thread. Schedule a store/save effect separately. |
| [`(settings/snapshot session)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/snapshot) | Capture detached values on the session owner thread before scheduling worker I/O. |
| [`(settings/versioned schema revision migrate)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/versioned) | Attach a positive revision and a migration from any supported older revision. Version 0 represents untagged app data. |

### `moi-settings/store`

`(import moi-settings/store:store)`

| Call | Purpose |
| --- | --- |
| [`(store/restore schema root file)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/store/restore) | Read a non-secret preference file with validated backup recovery and migrations. Older SDKs cannot load newer revisions. |
| [`(store/save key schema root file session)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/store/save) | Snapshot a live settings session and serialize saves on a dedicated worker lane. Use a distinct key per file. |
| [`(store/save! schema root file entries)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/store/save!) | Validate a detached association list and rotate a recoverable file on a worker. |
| [`(store/import-once! schema root file entries)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/store/import-once!) | Commit a validated first snapshot on a worker or return the existing entries and origin. |

### `moi-settings/shared-preferences`

`(import moi-settings/shared-preferences:legacy)`

| Call | Purpose |
| --- | --- |
| [`(legacy/service key content)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/shared-preferences/service) | Mount a read-only SharedPreferences reader on Android. Wait for the ready event before submitting a request. No permissions are added. |
| [`(legacy/field file name target)`<br>`(legacy/field file name target convert)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/shared-preferences/field) | Select a single key from one private preferences file in this app. Rename it and optionally convert its value. Missing keys are omitted. |
| [`(legacy/read! key fields)`<br>`(legacy/read! key fields timeout-ms)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/shared-preferences/read!) | Read only selected preferences on an Android worker. One request per mount at a time. Match the service-reply ID and cancel with view/cancel-service-command!. |
| [`(legacy/entries fields bytes)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/shared-preferences/entries) | Decode a bounded reply (512 KiB) without writing files. Booleans, exact integers, finite floats, strings and sorted string sets are supported. Missing keys are omitted. |
| [`(legacy/import-once key schema root snapshot fields bytes)`](https://moi-meta.github.io/moi/v2.16.0/#moi-settings@0.5.0/shared-preferences/import-once) | Decode on the settings worker lane and import only if no snapshot or backup exists. Never writes Android preferences. Use the same selection as read!. |

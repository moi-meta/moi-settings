(library (moi-settings shared-preferences)
  (export service field read! entries import-once)
  (import (chezscheme) (prefix (moi view) view/)
          (prefix (moi system) system/)
          (prefix (moi async) async/) (prefix (moi-settings store) store/))

  (define (service key content)
    (if (eq? (system/platform) 'android)
        (view/native-service key "moi-settings-import" "" content)
        content))

  (define-record-type mapping (fields file key target convert))
  (define (checked-text who value limit)
    (unless (and (string? value) (<= 1 (string-length value) limit)
                 (<= (bytevector-length (string->utf8 value)) limit)
                 (not (memv #\nul (string->list value))))
      (error who "expected a nonempty name within the UTF-8 limit"))
    (string->immutable-string value))
  (define field
    (case-lambda
      [(file key target) (field file key target values)]
      [(file key target convert)
       (let ([name (checked-text 'field file 200)])
         (when (or (member name '("." "..")) (memv #\/ (string->list name))
                   (memv #\\ (string->list name)))
           (error 'field "expected a private preferences name, not a path"))
         (unless (and (symbol? target) (not (gensym? target)) (procedure? convert))
           (error 'field "expected a declared field name and optional converter"))
         (make-mapping name (checked-text 'field key 512) target convert))]))
  (define (request fields)
    (define files (make-hashtable string-hash string=?))
    (define targets (make-eq-hashtable))
    (define-values (port finish) (open-bytevector-output-port))
    (define (short n)
      (put-u8 port (fxsrl n 8))
      (put-u8 port (fxand n 255)))
    (define (name text)
      (let ([bytes (string->utf8 text)])
        (short (bytevector-length bytes))
        (put-bytevector port bytes)))
    (unless (and (list? fields) (<= 1 (length fields) 128) (for-all mapping? fields))
      (error 'read! "select 1 to 128 fields"))
    (short (length fields))
    (for-each
      (lambda (item)
        (let* ([file (mapping-file item)] [key (mapping-key item)] [target (mapping-target item)]
               [keys (hashtable-ref files file '())])
          (when (or (hashtable-contains? targets target) (member key keys))
            (error 'read! "duplicate source or destination field"))
          (hashtable-set! files file (cons key keys))
          (hashtable-set! targets target #t)
          (name file)
          (name key)))
      fields)
    (when (> (hashtable-size files) 8) (error 'read! "select at most eight files"))
    (finish))

  (define read!
    (case-lambda
      [(key fields) (read! key fields 10000)]
      [(key fields timeout-ms)
       (and (eq? (system/platform) 'android)
            (view/service-command! key "read" (request fields) timeout-ms))]))

  ;; Values are binary and length-delimited. Never intern source strings or
  ;; pass user preferences to the Scheme reader.
  (define (entries fields bytes)
    (define expected (request fields))
    (define end (and (bytevector? bytes) (bytevector-length bytes)))
    (define offset (bytevector-length expected))
    (define (bad) (error 'entries "invalid or mismatched preferences reply"))
    (define (take n)
      (let ([start offset])
        (set! offset (+ offset n))
        (when (> offset end) (bad))
        start))
    (define (text)
      (let* ([size (bytevector-u32-ref bytes (take 4) (endianness big))]
             [start (take size)] [raw (make-bytevector size)])
        (bytevector-copy! bytes start raw 0 size)
        (let ([value (utf8->string raw)])
          (unless (bytevector=? raw (string->utf8 value)) (bad))
          value)))
    (define (value kind)
      (case kind
        [(1) #f] [(2) #t]
        [(3) (bytevector-s64-ref bytes (take 8) (endianness big))]
        [(4) (let ([x (bytevector-ieee-single-ref bytes (take 4) (endianness big))])
               (unless (finite? x) (bad)) x)]
        [(5) (text)]
        [(6) (let ([count (bytevector-u16-ref bytes (take 2) (endianness big))])
               (when (> count 4096) (bad))
               (let loop ([n count] [items '()])
                 (if (zero? n) (reverse items)
                     (loop (- n 1) (cons (text) items)))))]
        [else (bad)]))
    (unless (and end (<= offset end 524288)) (bad))
    (do ([i 0 (+ i 1)]) ((= i offset))
      (unless (= (bytevector-u8-ref bytes i) (bytevector-u8-ref expected i)) (bad)))
    (let loop ([rest fields] [out '()])
      (if (null? rest)
          (begin (unless (= offset end) (bad)) (reverse out))
          (let ([item (car rest)] [kind (bytevector-u8-ref bytes (take 1))])
            (loop (cdr rest)
              (if (zero? kind) out
                  (cons (cons (mapping-target item) ((mapping-convert item) (value kind))) out)))))))

  (define (import-once key schema root file fields bytes)
    (unless (and (bytevector? bytes) (<= (bytevector-length bytes) 524288))
      (error 'import-once "invalid preferences reply"))
    (let ([input (bytevector-copy bytes)] [selection (list-copy fields)]
          [name (string->immutable-string file)])
      (async/perform key
        (lambda (report cancelled?)
          (let ([data (entries selection input)])
            (unless (cancelled?)
              (let-values ([(items origin) (store/import-once! schema root name data)])
                (list origin items)))))
        #f 'moi-settings))))

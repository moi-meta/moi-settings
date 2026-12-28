(library (moi-settings)
  (export defsettings versioned defaults with-defaults encode
          decode open get set! snapshot)
  (import (except (chezscheme) set!) (prefix (moi reactive) reactive/))

  (define-record-type schema (fields fields revision migrate))
  (define-record-type session (fields schema cells))

  ;; Keep ordinary preference data portable, including list-valued fields.
  ;; A value obtained from a session must not mutate a signal behind its back.
  (define (copy value)
    ;; Bound expansion of shared sublists and strings as well as input size.
    (define remaining (box 1048576))
    (define (charge n)
      (when (< (unbox remaining) n) (error 'settings "preference exceeds size limit"))
      (set-box! remaining (- (unbox remaining) n)))
    (let recur ([v value] [depth 0])
      (charge 1)
      (cond [(> depth 32) (error 'settings "preference is nested too deeply")]
            [(string? v) (charge (string-length v)) (string-copy v)]
            [(or (boolean? v) (and (symbol? v) (not (gensym? v)))
                 (and (real? v) (finite? v))) v]
            [(list? v) (map (lambda (item) (recur item (+ depth 1))) v)]
            [else (error 'settings "expected plain preference data")])))
  (define (kind value)
    (cond [(boolean? value) boolean?] [(symbol? value) symbol?]
          [(real? value) real?] [(string? value) string?]
          [(list? value) list?] [else (error 'defsettings "invalid default")]))
  (define (validate field value)
    (let ([v (copy value)])
      (unless ((caddr field) v) (error 'settings "invalid preference" (car field)))
      v))
  (define field
    (case-lambda
      [(key initial) (field key initial (kind initial))]
      [(key initial check)
       (unless (procedure? check) (error 'defsettings "expected a validator" key))
       (let ([f (list key initial check)])
         (list key (validate f initial) check))]))
  (define-syntax defsettings
    (lambda (form)
      (syntax-case form ()
        [(_ name [key initial extra ...] ...)
         (and (identifier? #'name)
              (pair? (syntax->list #'(key ...)))
              (for-all identifier? (syntax->list #'(key ...)))
              (for-all (lambda (e) (<= (length (syntax->list e)) 1))
                       (syntax->list #'((extra ...) ...))))
         (let loop ([keys (syntax->datum #'(key ...))])
           (cond [(null? keys)
                  #'(define name
                      (make-schema (list (field 'key initial extra ...) ...) 1 #f))]
                 [(memq (car keys) (cdr keys))
                  (syntax-violation 'defsettings "duplicate preference" form)]
                 [else (loop (cdr keys))]))]
        [_ (syntax-violation 'defsettings "expected a name and [key default optional-validator] rows" form)])))
  (define (versioned schema revision migrate)
    (unless (and (fixnum? revision) (positive? revision) (procedure? migrate))
      (error 'versioned "expected a positive revision and a migration procedure"))
    (make-schema (schema-fields schema) revision migrate))
  (define (defaults schema)
    (map (lambda (f) (cons (car f) (copy (cadr f)))) (schema-fields schema)))
  ;; Validate a partial snapshot without mutating a live session. A missing
  ;; field and an explicit false value must remain distinguishable.
  (define (with-defaults schema entries)
    (define overrides (make-eq-hashtable))
    (unless (list? entries) (error 'with-defaults "expected a field association list"))
    (for-each
      (lambda (p)
        (unless (and (pair? p) (symbol? (car p)) (assq (car p) (schema-fields schema)))
          (error 'with-defaults "unknown preference or malformed field"))
        (when (hashtable-contains? overrides (car p))
          (error 'with-defaults "duplicate preference" (car p)))
        (hashtable-set! overrides (car p) (cdr p)))
      entries)
    (map (lambda (field)
           (let ([key (car field)])
             (cons key (validate field (hashtable-ref overrides key (cadr field))))))
         (schema-fields schema)))
  (define (checked schema data)
    (let ([fields (schema-fields schema)])
      (unless (and (list? data) (= (length fields) (length data)) (for-all pair? data))
        (error 'settings "expected one entry for each declared field"))
      (map (lambda (f)
             (let ([p (assq (car f) data)])
               (unless p (error 'settings "missing preference" (car f)))
               (cons (car f) (validate f (cdr p)))))
           fields)))
  (define (encode schema data)
    (format "~s" (list 'moi-settings (schema-revision schema) (checked schema data))))
  (define decode
    (case-lambda
      [(schema text) (decode schema text (lambda () (error 'decode "newer settings revision")))]
      [(schema text newer)
       (unless (<= (string-length text) 1048576) (error 'decode "oversized settings"))
       (let* ([in (open-input-string text)] [datum (read in)]
              [tag? (and (pair? datum) (eq? 'moi-settings (car datum)))]
              [revision (if tag?
                            (if (and (list? datum) (= (length datum) 3)
                                     (fixnum? (cadr datum)) (positive? (cadr datum)))
                                (cadr datum)
                                (error 'decode "invalid settings header"))
                            0)]
              [payload (if tag? (caddr datum) datum)])
         (unless (and (not (eof-object? datum)) (eof-object? (read in)))
           (error 'decode "expected exactly one datum"))
         (cond [(> revision (schema-revision schema))
                (newer) (error 'decode "newer settings revision")]
               [(= revision (schema-revision schema)) (checked schema payload)]
               [(schema-migrate schema)
                (checked schema ((schema-migrate schema) revision payload))]
               [else (error 'decode "migration required")]))]))
  (define open
    (case-lambda
      [(schema) (open schema (defaults schema))]
      [(schema data)
       (make-session schema
         (map (lambda (p) (cons (car p) (reactive/signal (cdr p) (car p))))
              (checked schema data)))]))
  (define (cell session key)
    (let ([p (assq key (session-cells session))])
      (unless p (error 'settings "unknown field" key))
      (cdr p)))
  (define (get session key) (copy (reactive/get (cell session key))))
  (define (set! session key value)
    (let ([target (cell session key)])
      (reactive/set-value! target
        (validate (assq key (schema-fields (session-schema session))) value))))
  (define (snapshot session)
    (map (lambda (p) (cons (car p) (copy (reactive/peek (cdr p)))))
         (session-cells session))))

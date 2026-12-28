(library (moi-settings store)
  (export restore save! save import-once!)
  (import (chezscheme) (prefix (moi-settings) settings/)
          (prefix (moi files) files/) (prefix (moi async) async/))

  ;; read-snapshot treats decoder errors as damage. A newer file is valid
  ;; data, so escape that recovery path before it can rotate either copy.
  (define (protect-newer schema work)
    (let ([result
           (call/cc
             (lambda (abort)
               (define (decode text)
                 (settings/decode schema text (lambda () (abort #f))))
               (call-with-values (lambda () (work decode)) list)))])
      (unless result (error 'settings "upgrade required, newer settings preserved"))
      (apply values result)))
  (define (restore schema root name)
    (protect-newer schema
      (lambda (decode)
        (let-values ([(data origin) (files/read-snapshot root name decode)])
          (values (or data (settings/defaults schema)) origin)))))
  (define writer (make-mutex))
  (define (write! schema root name data)
    (protect-newer schema
      (lambda (decode)
        (files/write-snapshot! root name (settings/encode schema data) decode))))
  (define (save! schema root name data)
    (with-mutex writer (write! schema root name data)))

  ;; A valid snapshot is the commit marker. No separate flag can get out of
  ;; step with an interrupted atomic replacement. Serialize the recheck with
  ;; ordinary saves and competing imports in this process.
  (define (import-once! schema root name entries)
    (with-mutex writer
      (let-values ([(items origin) (restore schema root name)])
        (if (or (not (eq? origin 'missing)) (null? entries))
            (values items origin)
            (let ([next (settings/with-defaults schema entries)])
              (write! schema root name next)
              (values next 'imported))))))
  (define (save key schema root name session)
    (let ([data (settings/snapshot session)])
      (async/perform key
        (lambda (report cancelled?)
          (unless (cancelled?) (save! schema root name data))
          #t)
        #f 'moi-settings))))

(library (moi-settings store)
  (export restore save! save)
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
  (define (save! schema root name data)
    (protect-newer schema
      (lambda (decode)
        (files/write-snapshot! root name (settings/encode schema data) decode))))
  (define (save key schema root name session)
    (let ([data (settings/snapshot session)])
      (async/perform key
        (lambda (report cancelled?)
          (unless (cancelled?) (save! schema root name data))
          #t)
        #f 'moi-settings))))

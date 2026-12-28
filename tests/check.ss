(import (chezscheme) (moi test) (prefix (moi-settings) settings/)
        (prefix (moi reactive) reactive/))

(settings/defsettings Preferences
  [theme 'system (lambda (x) (memq x '(dark light system)))]
  [volume 0.8 (lambda (v) (and (real? v) (<= 0 v 1)))]
  [names '()])

(test "Each field owns its signal and callers cannot mutate stored values"
  (define p (settings/open Preferences))
  (define other (settings/open Preferences))
  (define calls 0)
  (define volume (reactive/computed (lambda () (set! calls (+ calls 1)) (settings/get p 'volume))))
  (define input (list (string-copy "abc")))
  (expect (reactive/get volume) => 0.8)
  (settings/set! p 'theme 'dark)
  (expect (reactive/get volume) => 0.8)
  (expect calls => 1)
  (settings/set! p 'volume 0.1)
  (expect (reactive/get volume) => 0.1)
  (expect calls => 2)
  (expect (settings/get other 'theme) => 'system)
  (expect-raises condition? (settings/set! p 'volume 2))
  (expect-raises condition? (settings/set! p 'theme 'invalid))
  (expect-raises condition? (settings/set! p 'typo 1))
  (expect-raises condition? (settings/set! p 'names #t))
  (settings/set! p 'names input)
  (string-fill! (car input) #\x)
  (string-fill! (car (settings/get p 'names)) #\y)
  (expect (settings/get p 'names) => '("abc"))
  (expect (settings/decode Preferences (settings/encode Preferences (settings/snapshot p))) =>
    (settings/snapshot p)))

(test "Old revisions migrate once, malformed, duplicate and newer fields fail"
  (define calls 0)
  (define upgraded
    (settings/versioned Preferences 2
      (lambda (rev data)
        (set! calls (+ calls 1))
        (unless (= rev 1) (error 'upgrade "unexpected"))
        (append data '((names))))))
  (define current
    (settings/decode upgraded "(moi-settings 1 ((theme . dark) (volume . 0.3)))"))
  (expect (settings/decode upgraded (settings/encode upgraded current)) => current)
  (expect calls => 1)
  (for-each (lambda (s) (expect-raises condition? (settings/decode Preferences s)))
    '("" "()" "(moi-settings 1 ()) junk" "(moi-settings 1 ((theme . light) (theme . light) (names)))"
      "(moi-settings 3 ())" "(moi-settings 1 ((theme . light) (volume . 0.4) (names . #t)))")))

(test "Partial imports preserve false, zero, order and detached lists"
  (settings/defsettings Options [enabled #t] [count 42] [names '()])
  (define value (string-copy "before"))
  (define data (settings/with-defaults Options
    (list (list 'names value) '(enabled . #f) '(count . 0))))
  (string-fill! value #\x)
  (expect data => '((enabled . #f) (count . 0) (names "before")))
  (expect (settings/with-defaults Options '()) => (settings/defaults Options))
  (expect (settings/with-defaults Preferences '((theme . dark))) =>
    '((theme . dark) (volume . 0.8) (names))))

(test "Partial imports reject duplicates, invalid values and unknown fields"
  (for-each (lambda (entries)
              (expect-raises condition? (settings/with-defaults Preferences entries)))
    '(((theme . dark) (theme . light)) ((volume . 2)) ((names . "text"))
      ((names . #f)) ((typo . 0)) ((volume . +nan.0)) ((theme . light) . error)
      (("theme" . dark)) (theme))))

(test "Malformed declarations fail during expansion"
  (for-each (lambda (s)
    (expect-raises syntax-violation?
      (expand s (environment '(chezscheme) '(prefix (moi-settings) settings/)))))
    '((settings/defsettings Empty)
      (settings/defsettings Bad [x 1] [x 2])
      (settings/defsettings Bad [x 1 number? more]))))

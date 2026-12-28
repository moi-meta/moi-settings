(library (prefs-fixture)
  (export seed)
  (import (chezscheme) (prefix (moi view) view/))
  (define (seed content) (view/native-service 'seed "prefs-fixture" "" content)))

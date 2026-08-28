(import (chezscheme))

(optimize-level 3)
(compile-program "hello.ss" "build/hello-chez.so")

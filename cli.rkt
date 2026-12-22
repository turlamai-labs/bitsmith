#lang racket/base

;; Bitsmith command line: one entry per operation of the agent operation
;; table (#28). Usage:
;;
;;   racket cli.rkt --help
;;   racket cli.rkt inspect path=fw.hex
;;   racket cli.rkt crc path=fw.hex preset=CRC-32/MPEG-2 start=0x08008000 end=0x0800FFFF
;;   racket cli.rkt crc path=fw.bin preset=sum8 start=0x08000000 end=0x0800000F value=reject
;;
;; Results print as JSON; the exit code is 0 for success, 1 when the
;; operation reports an error (printed as JSON on stdout), 2 for usage
;; errors.

(require keel/cli
         "shared/engine/main.rkt"
         "shared/engine/operations.rkt")

(module+ main
  (exit (operations-cli bitsmith-operations
                        (current-command-line-arguments)
                        #:program "bitsmith"
                        #:version app-version)))

#lang racket/base

;; Agent entry point contract (#28): the operation table is the whole agent
;; surface. It detects and parses firmware images, verifies record
;; checksums and computes CRCs; editing and conversion stay out until
;; their contract is worked out.

(require json
         keel/cli
         keel/error
         keel/operation
         rackunit
         racket/file
         racket/format
         racket/port
         "operations.rkt")

(define good-line ":04000000DEADBEEFC4")
(define bad-line ":04000000DEADBEEF00")
(define base-line ":020000040800F2")
(define eof-line ":00000001FF")

(define (make-hex lines)
  (define path (make-temporary-file "bitsmith~a.hex"))
  (call-with-output-file*
   path
   #:exists 'truncate
   (lambda (out)
     (for ([line (in-list lines)])
       (displayln line out))))
  path)

(define (ok-value name input)
  (define result (call-operation bitsmith-operations (symbol->string name) input))
  (unless (call-result-ok? result)
    (raise (format "~a failed: ~a" name (call-result-value result))))
  (call-result-value result))

(define (error-code name input)
  (define result (call-operation bitsmith-operations (symbol->string name) input))
  (when (call-result-ok? result)
    (raise (format "~a unexpectedly succeeded" name)))
  (app-error-code (call-result-value result)))

(define (cli . args)
  (define out (open-output-string))
  (define code (operations-cli bitsmith-operations args
                               #:program "bitsmith" #:version "test" #:out out))
  (cons code (with-input-from-string (get-output-string out) read-json)))

;; ---- inspect ----------------------------------------------------------------

(define good-path (make-hex (list base-line good-line eof-line)))
(define inspection (ok-value 'inspect (hash "path" (path->string good-path))))

(check-equal? (hash-ref inspection "kind") "intel")
(check-equal? (hash-ref inspection "records") 3)
(check-equal? (hash-ref inspection "valid") 3)
(check-equal? (hash-ref inspection "invalid") '())
(check-equal? (hash-ref inspection "data-bytes") 4)
(check-equal? (hash-ref inspection "min") #x08000000)
(check-equal? (hash-ref inspection "max") #x08000003)
(check-equal? (length (hash-ref inspection "segments")) 1)
(check-equal? (hash-ref inspection "span") 4)

(define bad-path (make-hex (list base-line good-line bad-line eof-line)))
(define bad-inspection (ok-value 'inspect (hash "path" (path->string bad-path))))
(check-equal? (hash-ref bad-inspection "valid") 3)
(define bad-record (car (hash-ref bad-inspection "invalid")))
(check-equal? (hash-ref bad-record "index") 2)
(check-equal? (hash-ref bad-record "stored") 0)
(check-equal? (hash-ref bad-record "expected") #xC4)

;; A malformed line has no stored checksum at all: the field is omitted.
(define malformed-path (make-hex (list base-line "not-a-record" good-line eof-line)))
(define malformed-inspection (ok-value 'inspect (hash "path" (path->string malformed-path))))
(define malformed-record (car (hash-ref malformed-inspection "invalid")))
(check-equal? (hash-ref malformed-record "raw") "not-a-record")
(check-false (hash-has-key? malformed-record "stored"))

;; ---- crc --------------------------------------------------------------------

(define (crc-input path preset start end [value #f])
  (define input (hash "path" (path->string path) "preset" preset
                      "start" start "end" end))
  (if value (hash-set input "value" value) input))

(define crc (ok-value 'crc (crc-input good-path "CRC-32/MPEG-2" "0x08000000" "0x08000003")))
(check-equal? (hash-ref crc "preset") "CRC-32/MPEG-2")
;; Golden value for the standard MPEG-2 parameters (xorout 0, #30); the
;; engine's crc.rkt check value for "123456789" is 0x0376E6E7.
(check-equal? (hash-ref crc "value") "0x81DA1A18")
(check-equal? (hash-ref crc "bits") 32)
(check-equal? (hash-ref crc "count") 4)
(check-equal? (hash-ref crc "gaps") 0)

(define sum (ok-value 'crc (crc-input good-path "sum8" "0x08000000" "0x08000003")))
(check-equal? (hash-ref sum "value") "0x38")

;; Decimal addresses are accepted; the result reports them back as integers.
(define decimal (ok-value 'crc (crc-input good-path "sum8" "134217728" "134217731")))
(check-equal? (hash-ref decimal "start") #x08000000)

;; Unmapped bytes inside the range are filled with 0xFF by default.
(define across-gap (ok-value 'crc (crc-input good-path "sum8" "0x08000000" "0x08000007")))
(check-equal? (hash-ref across-gap "gaps") 4)
(check-equal? (hash-ref across-gap "value") "0x34")

;; ---- errors -----------------------------------------------------------------

(check-equal? (error-code 'crc (crc-input good-path "CRC-99" "0x08000000" "0x08000003"))
              "err-unknown-preset")
(check-equal? (error-code 'crc (crc-input good-path "sum8" "0x08000000" "0x08000007" "reject"))
              "err-crc-unmapped-at")
(check-equal? (error-code 'inspect (hash "path" "no-such-file.hex"))
              "file-not-found")
(check-equal? (error-code 'crc (hash "path" (path->string good-path)))
              "invalid-args")

;; ---- CLI --------------------------------------------------------------------

(define run (cli "inspect" (string-append "path=" (path->string good-path))))
(check-equal? (car run) 0)
(check-equal? (hash-ref (cdr run) 'kind) "intel")

(define failed (cli "crc" (string-append "path=" (path->string good-path))
                    "preset=CRC-99" "start=0x08000000" "end=0x08000003"))
(check-equal? (car failed) 1)
(check-equal? (hash-ref (hash-ref (cdr failed) 'error) 'code) "err-unknown-preset")

(define unknown (cli "no-such-operation"))
(check-equal? (car unknown) 2)
(check-equal? (hash-ref (hash-ref (cdr unknown) 'error) 'code) "usage")

(define listing (cli "--help"))
(check-equal? (car listing) 0)
(check-equal? (hash-ref (cdr listing) 'program) "bitsmith")
(check-equal? (map (lambda (op) (hash-ref op 'name)) (hash-ref (cdr listing) 'operations))
               '("crc" "inspect"))

#lang racket/base

;; Bitsmith's agent operation table (#28): format detection, parsing with
;; checksum verification and CRC over an address range. Editing and
;; conversion stay in the GUI until their contract is worked out.
;;
;; The table feeds both entry points the family policy requires — a CLI
;; through keel/cli and an MCP server through mcp-stdio — so one
;; declaration fixes names, parameter types, result types and permissions
;; for both. Handlers are thin adapters over shared/engine/main.rkt; the
;; parsing and CRC rules stay there.

(require keel/error
         keel/operation
         keel/schema
         keel/value
         racket/file
         racket/format
         racket/path
         "image.rkt"
         "main.rkt"
         "ops.rkt")

(provide bitsmith-schema
         bitsmith-operations)

;; ---- helpers ----------------------------------------------------------------

(define (->string value)
  (if (string? value) value (format "~a" value)))

(define (hex-string value width)
  (string-append "0x"
                 (string-upcase (~r value #:base 16 #:min-width width
                                           #:pad-string "0"))))

;; Engine errors carry a stable key; expose it as the app-error code and
;; localize the message in English (agents read it, not the GUI). Handlers
;; wrap their body in `guarded`: keel handlers must return an app-error,
;; not raise one.
(define (engine-failure e)
  (make-app-error (symbol->string (exn:fail:bitsmith-key e))
                  (error-text "en" e)
                  (hasheq)))

(struct missing-file (path) #:transparent)

(define (missing-file-error e)
  (make-app-error "file-not-found"
                  (string-append "no such file: " (missing-file-path e))
                  (hasheq)))

(define (guarded thunk)
  (with-handlers ([missing-file? missing-file-error]
                  [exn:fail:bitsmith? engine-failure])
    (thunk)))

(define (load-image path)
  (unless (file-exists? path) (raise (missing-file path)))
  (make-workspace-from-bytes (->string (file-name-from-path path))
                             (file->bytes path)))

(define (range-out r)
  (hash "start" (hash-ref r 'start)
        "end" (hash-ref r 'end)
        "size" (hash-ref r 'size)))

;; ---- schema -----------------------------------------------------------------

(define Range
  (schema-record
   'Range
   (list (schema-field 'start Int64)
         (schema-field 'end Int64)
         (schema-field 'size Int64))))

(define InvalidRecord
  (schema-record
   'InvalidRecord
   (list (schema-field 'index Int64)
         (schema-field 'raw String)
         (schema-field 'stored (optional-type Int64))
         (schema-field 'expected (optional-type Int64)))))

(define Inspection
  (schema-record
   'Inspection
   (list (schema-field 'name String)
         (schema-field 'kind String)
         (schema-field 'format String)
         (schema-field 'records Int64)
         (schema-field 'valid Int64)
         (schema-field 'invalid (list-type (reference-type 'InvalidRecord)))
         (schema-field 'data-bytes Int64)
         (schema-field 'span Int64)
         (schema-field 'min (optional-type Int64))
         (schema-field 'max (optional-type Int64))
         (schema-field 'segments (list-type (reference-type 'Range)))
         (schema-field 'gaps (list-type (reference-type 'Range))))))

(define Crc
  (schema-record
   'Crc
   (list (schema-field 'preset String)
         (schema-field 'start Int64)
         (schema-field 'end Int64)
         (schema-field 'value String)
         (schema-field 'bits Int64)
         (schema-field 'count Int64)
         (schema-field 'gaps Int64)
         (schema-field 'poly String)
         (schema-field 'init String)
         (schema-field 'xor String)
         (schema-field 'reflect Bool))))

(define bitsmith-schema
  (make-app-schema "bitsmith" 1 #:records (list Range InvalidRecord Inspection Crc)))

;; ---- handlers ---------------------------------------------------------------

(define (invalid-record-out r)
  (define (opt key)
    (define v (hash-ref r key))
    (if (eq? v 'null) '() (list (cons (symbol->string key) v))))
  (make-immutable-hash
   (append (list (cons "index" (hash-ref r 'index))
                 (cons "raw" (hash-ref r 'raw)))
           (opt 'stored)
           (opt 'expected))))

(define (inspect-out ws)
  (define img (workspace-image ws))
  (define records (workspace-records ws))
  (define invalid (filter (lambda (r) (not (hash-ref r 'ok #f))) records))
  (define-values (lo hi) (image-bounds img))
  (define (opt v)
    (if v (list (cons "min" v) (cons "max" hi)) '()))
  (make-immutable-hash
   (append
    (list (cons "name" (workspace-name ws))
          (cons "kind" (symbol->string (workspace-kind ws)))
          (cons "format" (hash-ref (workspace-summary "en" ws) 'format-label))
          (cons "records" (length records))
          (cons "valid" (- (length records) (length invalid)))
          (cons "invalid" (map invalid-record-out invalid))
          (cons "data-bytes" (image-total img))
          (cons "span" (image-span img))
          (cons "segments" (map range-out (image-segments img)))
          (cons "gaps" (map range-out (image-gaps img))))
    (opt lo))))

(define (crc-out ws preset start end value)
  (define params
    (op-params 'crc (hasheq 'preset preset 'start start 'end end
                            'value (or value "0xFF"))))
  (define raw (op-crc (workspace-image ws) params))
  (define bits (hash-ref raw 'bits))
  (make-immutable-hash
   (list (cons "preset" preset)
         (cons "start" (hash-ref params 'start))
         (cons "end" (hash-ref params 'end))
         (cons "value" (hex-string (hash-ref raw 'value) (quotient bits 4)))
         (cons "bits" bits)
         (cons "count" (hash-ref raw 'count))
         (cons "gaps" (hash-ref raw 'gaps))
         (cons "poly" (hex-string (hash-ref raw 'poly) (quotient bits 4)))
         (cons "init" (hex-string (hash-ref raw 'init) (quotient bits 4)))
         (cons "xor" (hex-string (hash-ref raw 'xor) (quotient bits 4)))
         (cons "reflect" (hash-ref raw 'reflect)))))

;; ---- operation table --------------------------------------------------------

(define bitsmith-operations
  (make-operation-table
   (list
    (make-operation
     'inspect
     (list (schema-parameter 'path String))
     (reference-type 'Inspection)
     '("file-not-found" "err-file-too-large" "err-no-valid-records" "err-unreadable")
     #:description
     "Detect the format of a firmware image (Intel HEX, Motorola S-record, ELF,
raw BIN), parse it and verify every record checksum. Reports the memory
layout: populated segments, gaps between them and the records that failed
verification. Raw BIN is placed at 0x08000000, the same assumption the GUI
shows."
     #:permission 'read
     #:handler
     (lambda (input)
       (guarded
        (lambda ()
          (inspect-out (load-image (hash-ref input "path")))))))
    (make-operation
     'crc
     (list (schema-parameter 'path String)
           (schema-parameter 'preset String)
           (schema-parameter 'start String)
           (schema-parameter 'end String)
           (schema-parameter 'value (optional-type String)))
     (reference-type 'Crc)
     '("file-not-found" "err-unknown-preset" "err-crc-unmapped-at"
       "err-range-out-of-order" "err-range-too-large" "err-value-out-of-range"
       "err-empty-image")
     #:description
     "Compute a CRC or checksum over an inclusive address range of an image.
Preset: CRC-32/MPEG-2, CRC-32/BZIP2, CRC-32/ISO-HDLC, CRC-16/XMODEM or sum8. Addresses
accept 0x-prefixed hex or decimal. Unmapped bytes inside the range are
filled with value 0xFF (default) or 0x00; value reject fails with
err-crc-unmapped-at instead."
     #:permission 'read
     #:handler
     (lambda (input)
       (guarded
        (lambda ()
          (crc-out (load-image (hash-ref input "path"))
                   (hash-ref input "preset")
                   (hash-ref input "start") (hash-ref input "end")
                   (hash-ref input "value" #f)))))))
   bitsmith-schema))

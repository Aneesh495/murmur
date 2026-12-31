;;; Pure ordered exact-rational interval maps. Labels and coordinates are
;;; mathematical tokens, not files or media. No rendering or signal processing.
(define-module (murmur symbolic-timeline)
  #:use-module (murmur error)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-9)
  #:export (make-timeline timeline? timeline-length timeline-runs
            timeline-point timeline-compose
            timeline-preimages timeline-preimages-with-work timeline-source-profile
            timeline-compose-certificate verify-compose-certificate
            timeline-flatten-windows))

(define max-runs 100000)
(define (coord? x)
  (and (rational? x) (exact? x) (>= x 0)))

(define-record-type <timeline>
  (%timeline length entries inverse) timeline?
  (length timeline-length)
  (entries timeline-entries)
  (inverse timeline-inverse))

;; Internal entry: (output-start label source-start source-end).
;; The source length equals the output length, in exact rational arithmetic.
(define (entry-end e) (+ (car e) (- (cadddr e) (caddr e))))

(define (checked-run r)
  (ensure (and (list? r) (= (length r) 3) (symbol? (car r))
               (coord? (cadr r)) (coord? (caddr r))
               (< (cadr r) (caddr r)))
          'timeline "expected nonempty labelled rational interval" r)
  r)

(define (make-timeline runs)
  (ensure (and (list? runs) (<= (length runs) max-runs))
          'timeline "invalid or oversized run list")
  (let loop ((rest runs) (at 0) (rev '()))
    (if (null? rest)
        (let ((entries (list->vector (reverse rev))))
          (%timeline at entries (delay (build-inverse-index entries))))
        (let* ((r (checked-run (car rest)))
               (label (car r)) (lo (cadr r)) (hi (caddr r))
               (end (+ at (- hi lo)))
               (prior (and (pair? rev) (car rev))))
          (if (and prior (eq? label (cadr prior))
                   (= lo (cadddr prior)))
              (loop (cdr rest) end
                    (cons (list (car prior) label (caddr prior) hi) (cdr rev)))
              (loop (cdr rest) end (cons (list at label lo hi) rev)))))))

(define (timeline-runs t)
  (ensure (timeline? t) 'timeline "expected timeline")
  (map (lambda (e) (list (cadr e) (caddr e) (cadddr e)))
       (vector->list (timeline-entries t))))

;; Binary search of strictly increasing output starts and ends.
(define (entry-at t point)
  (ensure (and (timeline? t) (coord? point) (< point (timeline-length t)))
          'timeline "point outside half-open output domain" point)
  (let ((v (timeline-entries t)))
    (let search ((lo 0) (hi (vector-length v)))
      (let* ((mid (quotient (+ lo hi) 2))
             (e (vector-ref v mid)))
        (cond ((< point (car e)) (search lo mid))
              ((>= point (entry-end e)) (search (+ mid 1) hi))
              (else e))))))

(define (timeline-point t p)
  (let ((e (entry-at t p)))
    (list (cadr e) (+ (caddr e) (- p (car e))))))

;; Windows are (start end) in the input timeline. Order is preserved, so
;; deletion, repetition and reordering remain visible. Empty windows are
;; identity-free and add no runs. Validate every window before creating output.
(define (timeline-compose t windows)
  (ensure (and (timeline? t) (list? windows) (<= (length windows) max-runs))
          'timeline "invalid timeline or oversized window list")
  (for-each
   (lambda (w)
     (ensure (and (list? w) (= (length w) 2)
                  (coord? (car w)) (coord? (cadr w))
                  (<= (car w) (cadr w) (timeline-length t)))
             'timeline "invalid source window" w))
   windows)
  (let outer ((todo windows) (rev '()) (n 0))
    (if (null? todo)
        (make-timeline (reverse rev))
        (let inner ((pos (caar todo)) (end (cadar todo)) (rev rev) (n n))
          (if (= pos end)
              (outer (cdr todo) rev n)
              (let* ((e (entry-at t pos))
                     (stop (min end (entry-end e)))
                     (source (+ (caddr e) (- pos (car e))))
                     (piece (list (cadr e) source (+ source (- stop pos)))))
                (ensure (< n max-runs) 'timeline "composition exceeds run budget")
                (inner stop end (cons piece rev) (+ n 1))))))))

;; A per-label balanced tree ordered by source start. The subtree's minimum
;; start and maximum end are exact half-open bounds. Never drop coincident
;; intervals: their distinct output starts are part of the answer.
(define (build-inverse-index entries)
  (let ((groups (make-hash-table)) (trees (make-hash-table)))
    (let collect ((i 0))
      (when (< i (vector-length entries))
        (let ((e (vector-ref entries i)))
          (hashq-set! groups (cadr e) (cons e (hashq-ref groups (cadr e) '()))))
        (collect (+ i 1))))
    (hash-for-each
     (lambda (label group)
       (let ((ordered (list->vector (sort group (lambda (a b) (< (caddr a) (caddr b)))))))
         (define (build lo hi)
           (if (= lo hi) #f
               (let* ((mid (quotient (+ lo hi) 2))
                      (e (vector-ref ordered mid))
                      (left (build lo mid))
                      (right (build (+ mid 1) hi))
                      (upper (max (cadddr e)
                                  (if left (vector-ref left 1) 0)
                                  (if right (vector-ref right 1) 0))))
                 (vector (caddr (vector-ref ordered lo)) upper e left right))))
         (hashq-set! trees label (build 0 (vector-length ordered)))))
     groups)
    trees))

;; Return positions and actual visited nodes. The lazy index is built only
;; on the first inverse query; subsequent queries reuse the immutable tree.
(define (timeline-preimages-with-work t label point)
  (ensure (and (timeline? t) (symbol? label) (coord? point))
          'timeline "invalid inverse source coordinate")
  (let ((visits 0) (matches '()))
    (define (walk node)
      (when node
        (set! visits (+ visits 1))
        (when (and (<= (vector-ref node 0) point) (< point (vector-ref node 1)))
          (let ((e (vector-ref node 2)))
            (when (and (<= (caddr e) point) (< point (cadddr e)))
              (set! matches (cons (+ (car e) (- point (caddr e))) matches))))
          (walk (vector-ref node 3))
          (walk (vector-ref node 4)))))
    (walk (hashq-ref (force (timeline-inverse t)) label #f))
    (list (sort matches <) visits)))

;; Every matching output point, ascending. Repeated occurrences are retained.
(define (timeline-preimages t label point)
  (car (timeline-preimages-with-work t label point)))

;; Exact source multiplicity partition over [lo, hi), including uncovered gaps.
;; The sweep processes grouped endpoint deltas, not individual positions.
;; Touching or overlapping runs can change multiplicity but not output order.
(define (timeline-source-profile t label lo hi)
  (ensure (and (timeline? t) (symbol? label) (coord? lo) (coord? hi)
               (<= lo hi))
          'timeline "invalid profile query")
  (if (= lo hi) '()
      (let* ((events
              (fold (lambda (e out)
                      (if (eq? label (cadr e))
                          (let ((a (max lo (caddr e)))
                                (b (min hi (cadddr e))))
                            (if (< a b)
                                (cons (cons a 1) (cons (cons b -1) out))
                                out))
                          out))
                    (list (cons lo 0) (cons hi 0))
                    (vector->list (timeline-entries t))))
             (ordered (sort events (lambda (a b) (< (car a) (car b))))))
        (define (extend rev a b depth)
          (cond ((= a b) rev)
                ((and (pair? rev) (= (caddar rev) depth))
                 (cons (list (caar rev) b depth) (cdr rev)))
                (else (cons (list a b depth) rev))))
        (let sweep ((rest ordered) (previous lo) (depth 0) (rev '()))
          (if (null? rest)
              (reverse rev)
              (let ((at (caar rest)))
                (let group ((remaining rest) (delta 0))
                  (if (and (pair? remaining) (= (caar remaining) at))
                      (group (cdr remaining) (+ delta (cdar remaining)))
                      (sweep remaining at (+ depth delta)
                             (extend rev previous at depth))))))))))

;; A detached composition certificate is (symbolic-compose-v1 runs rows).
;; Each row is (window-index output-start output-end input-start input-end
;;              label source-start source-end). Nonempty windows are split
;; maximally at the original run boundaries, not at arbitrary positions.
(define (timeline-compose-certificate t windows)
  (let ((claimed (timeline-runs (timeline-compose t windows))))
    (let outer ((todo windows) (wi 0) (output 0) (rev '()) (n 0))
      (if (null? todo)
          (list 'symbolic-compose-v1 claimed (reverse rev))
          (let inner ((pos (caar todo)) (end (cadar todo))
                      (output output) (rev rev) (n n))
            (if (= pos end)
                (outer (cdr todo) (+ wi 1) output rev n)
                (let* ((e (entry-at t pos))
                       (stop (min end (entry-end e)))
                       (next (+ output (- stop pos)))
                       (source (+ (caddr e) (- pos (car e)))))
                  (ensure (< n max-runs) 'timeline "certificate exceeds run budget")
                  (inner stop end next
                         (cons (list wi output next pos stop (cadr e)
                                     source (+ source (- stop pos))) rev)
                         (+ n 1)))))))))

(define max-verification-work 2000000)

;; Independent bounded verifier: rebuild a linear table from original runs.
;; It never calls entry-at, timeline-compose, or the certificate producer.
;; The conservative work cap bounds linear original-run scans; exhaustion
;; returns UNKNOWN, never INVALID or a partial positive assertion.
(define* (verify-compose-certificate t windows certificate
                                     #:optional (budget max-verification-work))
  (catch 'murmur
    (lambda ()
      (ensure (and (timeline? t) (list? windows) (<= (length windows) max-runs)
                   (exact-integer? budget) (<= 0 budget max-verification-work)
                   (list? certificate) (= (length certificate) 3)
                   (eq? (car certificate) 'symbolic-compose-v1)
                   (list? (cadr certificate)) (list? (caddr certificate))
                   (<= (length (cadr certificate)) max-runs)
                   (<= (length (caddr certificate)) max-runs))
              'timeline "invalid certificate envelope")
      (for-each
       (lambda (w)
         (ensure (and (list? w) (= (length w) 2)
                      (coord? (car w)) (coord? (cadr w))
                      (<= (car w) (cadr w) (timeline-length t)))
                 'timeline "invalid certificate window"))
       windows)
      (let* ((raw (timeline-runs t)) (claimed (cadr certificate))
             (rows (caddr certificate))
             (linear
              (let loop ((todo raw) (at 0) (rev '()))
                (if (null? todo) (reverse rev)
                    (let* ((r (car todo)) (end (+ at (- (caddr r) (cadr r)))))
                      (loop (cdr todo) end
                            (cons (list at end (car r) (cadr r)) rev)))))))
        (if (> (* (length raw) (length rows)) budget)
            'unknown
            (let outer ((todo windows) (wi 0) (output 0) (remaining rows) (pieces '()))
              (if (null? todo)
                  (if (and (null? remaining)
                           (equal? claimed (timeline-runs (make-timeline (reverse pieces)))))
                      'valid 'invalid)
                  (let inner ((pos (caar todo)) (end (cadar todo)) (output output)
                              (remaining remaining) (pieces pieces))
                    (if (= pos end)
                        (outer (cdr todo) (+ wi 1) output remaining pieces)
                        (let ((e (find (lambda (entry)
                                         (and (<= (car entry) pos) (< pos (cadr entry))))
                                       linear)))
                          (if (or (not e) (null? remaining)) 'invalid
                              (let* ((stop (min end (cadr e)))
                                     (next (+ output (- stop pos)))
                                     (source (+ (cadddr e) (- pos (car e))))
                                     (expected (list wi output next pos stop (caddr e)
                                                     source (+ source (- stop pos)))))
                                (if (not (equal? expected (car remaining))) 'invalid
                                    (inner stop end next (cdr remaining)
                                           (cons (list (caddr e) source
                                                       (+ source (- stop pos)))
                                                 pieces)))))))))))))
    (lambda args 'invalid)))

;; Flatten a two-stage window program to direct windows in the first domain.
;; The representation uses one abstract label for coordinate provenance.
;; This is exact interval algebra; no actual positions are materialized.
(define (timeline-flatten-windows domain-end first second)
  (ensure (and (coord? domain-end) (list? first) (<= (length first) max-runs))
          'timeline "invalid flatten domain")
  (for-each
   (lambda (w)
     (ensure (and (list? w) (= (length w) 2)
                  (coord? (car w)) (coord? (cadr w))
                  (<= (car w) (cadr w) domain-end))
             'timeline "invalid first-stage window"))
   first)
  (let* ((map-to-first
          (make-timeline
           (filter-map (lambda (w)
                         (and (< (car w) (cadr w))
                              (list 'original (car w) (cadr w))))
                       first)))
         (flattened (timeline-compose map-to-first second)))
    (map cdr (timeline-runs flattened))))

(use-modules (test) (murmur symbolic-timeline) (srfi srfi-1))

(test "canonical rational interval maps and half-open points"
  (let ((t (make-timeline '((a 2 3) (a 3 9/2) (b 1/2 5/2) (a 2 3)))))
    (check-equal 11/2 (timeline-length t))
    (check-equal '((a 2 9/2) (b 1/2 5/2) (a 2 3)) (timeline-runs t))
    (check-equal '(a 17/4) (timeline-point t 9/4))
    (check-equal '(b 1/2) (timeline-point t 5/2))
    (check-equal '(a 2) (timeline-point t 9/2))
    (check-error 'timeline (lambda () (timeline-point t 11/2)))
    (check-error 'timeline (lambda () (timeline-point t 1.0)))
    (check-error 'timeline (lambda () (timeline-point t -1)))
    (check-equal '() (timeline-runs (make-timeline '())))
    (check-error 'timeline (lambda () (make-timeline '((a 2 2)))))
    (check-error 'timeline (lambda () (make-timeline '((a 3 2)))))
    (check-error 'timeline (lambda () (make-timeline '((a 0 1.0)))))
    (check-error 'timeline (lambda () (make-timeline '((1 0 1)))))
    (check-error 'timeline (lambda () (timeline-compose t '((0 1) (2 6)))))))

(test "composition preserves label order and duplicate source positions"
  (let* ((t (make-timeline '((a 0 3) (b 10 12) (a 1 3))))
         (u (timeline-compose t '((4 7) (0 1) (1 4) (2 2)))))
    (check-equal '((b 11 12) (a 1 3) (a 0 3) (b 10 11))
                 (timeline-runs u))
    (check-equal 7 (timeline-length u))
    (check-equal '(b 11) (timeline-point u 0))
    (check-equal '(a 1) (timeline-point u 1))
    (check-equal '(a 0) (timeline-point u 3))
    (check-equal '(b 10) (timeline-point u 6))
    (check-equal '() (timeline-runs (timeline-compose t '((7 7)))))
    (check-equal (timeline-runs t)
                 (timeline-runs (timeline-compose t '((0 7)))))))

;; Independent finite oracle expands small integer-labelled source positions.
;; It does not call point lookup, normalization or composition.
(define (tokens runs)
  (append-map
   (lambda (r) (map (lambda (i) (list (car r) i))
                    (iota (- (caddr r) (cadr r)) (cadr r))))
   runs))
(define (cut xs w)
  (take (drop xs (car w)) (- (cadr w) (car w))))
(define (windows n)
  (append-map (lambda (a) (map (lambda (b) (list a b)) (iota (+ 1 (- n a)) a)))
              (iota (+ n 1))))
(define (materialize t)
  (map (lambda (i) (timeline-point t i)) (iota (timeline-length t))))

(test "ordered pair window composition matches finite token oracle"
  (for-each
   (lambda (raw)
     (let* ((xs (tokens raw)) (t (make-timeline raw)) (ws (windows (length xs))))
       (check-equal xs (materialize t))
       (for-each
        (lambda (a)
          (for-each
           (lambda (b)
             (let* ((got (timeline-compose t (list a b)))
                    (expected (append (cut xs a) (cut xs b))))
               (check-equal expected (materialize got))
               (check-equal expected (tokens (timeline-runs got)))
               (check-equal (length expected) (timeline-length got))))
           ws))
        ws)))
   '(() ((a 0 3)) ((a 1 3) (a 3 5))
     ((a 0 3) (b 4 6)) ((a 0 2) (a 0 2)) ((a 1 3) (b 0 2) (a 1 3)))))

(test "composition handles rational and huge coordinates without expansion"
  (let* ((n (expt 10 20))
         (t (make-timeline (list (list 'x n (+ n 1/3))
                                 (list 'y 3/7 (+ 3/7 2/3)))))
         (u (timeline-compose t '((1/6 1/2) (3/4 1)))))
    (check-equal 7/12 (timeline-length u))
    (check-equal (list 'x (+ n 1/6)) (timeline-point u 0))
    (check-equal '(y 3/7) (timeline-point u 1/6))
    (check-equal (list 'y (+ 3/7 5/12)) (timeline-point u 1/3))))

(test "inverse positions and source multiplicity retain repeated intervals"
  (let ((t (make-timeline '((a 0 3) (b 1 3) (a 1 4) (a 5 6)))))
    (check-equal '(1 5) (timeline-preimages t 'a 1))
    (check-equal '(7) (timeline-preimages t 'a 3))
    (check-equal '() (timeline-preimages t 'a 4))
    (check-equal '(3) (timeline-preimages t 'b 1))
    (check-equal '((0 1 1) (1 3 2) (3 4 1) (4 5 0) (5 6 1) (6 7 0))
                 (timeline-source-profile t 'a 0 7))
    (check-equal '((0 7 0)) (timeline-source-profile t 'absent 0 7))
    (check-equal '() (timeline-source-profile t 'a 4 4))
    (check-error 'timeline (lambda () (timeline-source-profile t 'a 4 3)))
    (check-error 'timeline (lambda () (timeline-preimages t 'a 1.0)))))

(define (profile-at profile p)
  (caddr (find (lambda (row) (<= (car row) p (- (cadr row) 1))) profile)))
(define (oracle-inverse xs label p)
  (filter-map (lambda (i) (and (equal? (list-ref xs i) (list label p)) i))
              (iota (length xs))))

(test "source partition and inverse agree with independent finite tokens"
  (for-each
   (lambda (raw)
     (let* ((t (make-timeline raw)) (xs (tokens raw)) (ws (windows (length xs))))
       (for-each
        (lambda (w)
          (let* ((u (timeline-compose t (list w w)))
                 (expanded (append (cut xs w) (cut xs w))))
            (for-each
             (lambda (label)
               (let ((profile (timeline-source-profile u label 0 7)))
                 (for-each
                  (lambda (p)
                    (let ((wanted (oracle-inverse expanded label p)))
                      (check-equal wanted (timeline-preimages u label p))
                      (check-equal (length wanted) (profile-at profile p))))
                  (iota 7))
                 (check-equal
                  (count (lambda (item) (eq? (car item) label)) expanded)
                  (fold (lambda (row total)
                          (+ total (* (- (cadr row) (car row)) (caddr row))))
                        0 profile))))
             '(a b z))))
        ws)))
   '(() ((a 0 3)) ((a 1 3) (a 3 5)) ((a 0 3) (b 4 6))
     ((a 0 2) (a 0 2)) ((a 1 3) (b 0 2) (a 1 3)))))

(test "fractional multiplicity and endpoint cancellation remain exact"
  (let ((t (make-timeline '((x 0 1/2) (x 1/4 3/4) (x 3/4 1)))))
    (check-equal '(1/4 1/2) (timeline-preimages t 'x 1/4))
    (check-equal '((0 1/4 1) (1/4 1/2 2) (1/2 1 1) (1 5/4 0))
                 (timeline-source-profile t 'x 0 5/4))))

(test "detached exact certificate rejects missing reordered or forged rows"
  (let* ((t (make-timeline '((a 0 2) (b 3 5) (a 1 3))))
         (ws '((1 5) (0 2) (3 3)))
         (cert (timeline-compose-certificate t ws))
         (claimed (cadr cert))
         (rows (caddr cert)))
    (check-equal 'valid (verify-compose-certificate t ws cert))
    (check-equal claimed (timeline-runs (timeline-compose t ws)))
    (check-equal 'unknown (verify-compose-certificate t ws cert 0))
    (check-equal 'invalid (verify-compose-certificate t ws (list 'bad claimed rows)))
    (check-equal 'invalid (verify-compose-certificate t ws (list 'symbolic-compose-v1 claimed (cdr rows))))
    (check-equal 'invalid (verify-compose-certificate t ws (list 'symbolic-compose-v1 claimed (reverse rows))))
    (check-equal 'invalid (verify-compose-certificate t ws
                           (list 'symbolic-compose-v1 claimed (append rows (list (car rows))))))
    (check-equal 'invalid (verify-compose-certificate t ws
                           (list 'symbolic-compose-v1 claimed
                                 (cons (cons 99 (cdar rows)) (cdr rows)))))
    (check-equal 'invalid (verify-compose-certificate t ws
                           (list 'symbolic-compose-v1 '((a 0 1)) rows)))
    (check-equal 'invalid (verify-compose-certificate t '((0 2)) cert))
    (check-equal 'invalid (verify-compose-certificate
                           (make-timeline '((a 0 2) (z 3 5) (a 1 3))) ws cert))
    (check-equal 'invalid (verify-compose-certificate t '((1 99)) cert))
    (check-equal 'invalid (verify-compose-certificate t ws '()))
    (check-equal 'valid (verify-compose-certificate t '()
                         (timeline-compose-certificate t '()) 0))))

(test "detached certificates agree with independent finite token materialization"
  (for-each
   (lambda (raw)
     (let* ((xs (tokens raw)) (t (make-timeline raw)) (ws (windows (length xs))))
       (for-each
        (lambda (a)
          (for-each
           (lambda (b)
             (let* ((windows (list a b))
                    (cert (timeline-compose-certificate t windows))
                    (expected (append (cut xs a) (cut xs b))))
               (check-equal 'valid (verify-compose-certificate t windows cert))
               (check-equal expected (tokens (cadr cert)))))
           ws))
        ws)))
   '(() ((a 0 3)) ((a 1 3) (a 3 5)) ((a 0 3) (b 4 6))
     ((a 0 2) (a 0 2)) ((a 1 3) (b 0 2) (a 1 3)))))

(test "fractional detached certificate covers exact source shifts"
  (let* ((t (make-timeline '((r 1/7 4/7) (s 1 3/2))))
         (ws '((1/7 2/3) (0 1/7)))
         (cert (timeline-compose-certificate t ws)))
    (check-equal 'valid (verify-compose-certificate t ws cert))
    (check-equal (timeline-runs (timeline-compose t ws)) (cadr cert))
    (check-equal 'invalid (verify-compose-certificate t ws
                           (list 'symbolic-compose-v1 (cadr cert) (list '(0 . 1)))))))

(test "two-stage symbolic windows flatten to exact direct composition"
  (let* ((t (make-timeline '((a 0 4) (b 2 5) (a 1 4))))
         (first '((4 9) (0 3) (9 10) (10 10)))
         (second '((1 6) (0 2) (8 9)))
         (flat (timeline-flatten-windows (timeline-length t) first second))
         (nested (timeline-compose (timeline-compose t first) second))
         (direct (timeline-compose t flat)))
    (check-equal '((5 9) (0 1) (4 6) (9 10)) flat)
    (check-equal (timeline-runs nested) (timeline-runs direct))
    (check-equal (timeline-length nested) (timeline-length direct))
    (check-equal 'valid (verify-compose-certificate t flat
                         (timeline-compose-certificate t flat)))
    (check-error 'timeline (lambda () (timeline-flatten-windows 10 '((0 11)) '())))
    (check-error 'timeline (lambda () (timeline-flatten-windows 10 '((0 1)) '((0 2)))))
    (check-equal '() (timeline-flatten-windows 0 '((0 0)) '((0 0))))))

(test "flattening agrees with independent finite two-stage token oracle"
  (let* ((raw '((a 0 2) (b 3 5)))
         (xs (tokens raw)) (t (make-timeline raw)) (ws (windows (length xs))))
    (for-each
     (lambda (a)
       (for-each
        (lambda (b)
          (let* ((first (list a b))
                 (intermediate (append (cut xs a) (cut xs b))))
            (for-each
             (lambda (w)
               (let* ((second (list w))
                      (flat (timeline-flatten-windows (length xs) first second))
                      (expected (cut intermediate w)))
                 (check-equal expected (materialize (timeline-compose t flat)))
                 (check-equal (timeline-runs (timeline-compose (timeline-compose t first) second))
                              (timeline-runs (timeline-compose t flat)))))
             (windows (length intermediate)))))
        ws))
     ws)))

(test "rational window flattening retains exact boundaries and empty identity"
  (let* ((t (make-timeline '((a 2/3 5/3) (b 0 1))))
         (first '((1/3 4/3) (3/2 2)))
         (second '((1/2 5/4) (0 1/3)))
         (flat (timeline-flatten-windows 2 first second)))
    (check-equal (timeline-runs (timeline-compose (timeline-compose t first) second))
                 (timeline-runs (timeline-compose t flat)))))

(test "inverse tree prunes sparse labels and preserves coincident occurrence order"
  (let* ((raw (append-map (lambda (i)
                            (list (list 'a (* i 2) (+ (* i 2) 1))
                                  (list 'b (* i 3) (+ (* i 3) 1))))
                          (iota 1024)))
         (timeline (make-timeline raw)))
    (for-each
     (lambda (i)
       (let* ((query (+ (* i 2) 1/2))
              (result (timeline-preimages-with-work timeline 'a query)))
         (check-equal (list (+ (* i 2) 1/2)) (car result))
         (check-equal #t (< (cadr result) 30))
         (check-equal '() (timeline-preimages timeline 'a (+ (* i 2) 1)))))
     (iota 1024))
    (check-equal '(() 0) (timeline-preimages-with-work timeline 'absent 0))
    (let ((result (timeline-preimages-with-work timeline 'a 1001/2)))
      (format #t "Sparse inverse: ~a visited nodes for 2048 runs.~%" (cadr result))))
  (let* ((timeline (make-timeline (map (lambda (_) '(x 0 1)) (iota 256))))
         (result (timeline-preimages-with-work timeline 'x 1/3)))
    (check-equal (map (lambda (i) (+ i 1/3)) (iota 256)) (car result))
    (check-equal 256 (cadr result))
    (check-equal '() (timeline-preimages timeline 'x 1))))

;; Derive expected row boundaries directly from the original unit-spaced runs,
;; not from point lookup, composition, inverse index or the certificate producer.
(define (literal-unit-rows raw windows)
  (let outer ((todo windows) (wi 0) (output 0) (rev '()))
    (if (null? todo) (reverse rev)
        (let inner ((runs raw) (index 0) (output output) (rev rev))
          (if (null? runs)
              (outer (cdr todo) (+ wi 1) output rev)
              (let* ((lo (max index (caar todo)))
                     (hi (min (+ index 1) (cadar todo)))
                     (r (car runs)))
                (if (< lo hi)
                    (let* ((source (+ (cadr r) (- lo index)))
                           (next (+ output (- hi lo))))
                      (inner (cdr runs) (+ index 1) next
                             (cons (list wi output next lo hi (car r)
                                         source (+ source (- hi lo))) rev)))
                    (inner (cdr runs) (+ index 1) output rev))))))))

(test "composition and certificate share one initial search per nonempty window"
  (let* ((raw (map (lambda (i)
                     (list (if (even? i) 'a 'b) (+ (* i 3) 1/7) (+ (* i 3) 8/7)))
                   (iota 512)))
         (timeline (make-timeline raw))
         (ws '((1/2 1023/2) (512 512) (10 12) (0 1) (10 12)))
         (expected (literal-unit-rows raw ws))
         (composed (timeline-compose-with-work timeline ws))
         (certified (timeline-compose-certificate-with-work timeline ws))
         (certificate (car certified)))
    (check-equal 517 (length expected))
    (check-equal expected (caddr certificate))
    (check-equal (map (lambda (row) (list-tail row 5)) expected)
                 (timeline-runs (car composed)))
    (check-equal '(4 517) (cdr composed))
    (check-equal '(4 517) (cdr certified))
    (check-equal 'valid (verify-compose-certificate timeline ws certificate))
    (check-equal '(0 0) (cdr (timeline-compose-with-work timeline '((512 512)))))
    (check-equal '(0 0) (cdr (timeline-compose-certificate-with-work timeline '())))
    (check-error 'timeline (lambda () (timeline-compose-with-work timeline '((0 1) (0 513)))))
    (format #t "Window cursor: ~a initial searches, ~a maximal pieces; certificate uses one traversal.~%"
            (cadr certified) (caddr certified))))

(test "raw piece budget holds even across repeated windows"
  (let* ((timeline (make-timeline '((a 0 1) (b 0 1))))
         (windows (map (lambda (_) '(0 2)) (iota 50001))))
    (check-error 'timeline (lambda () (timeline-compose timeline windows)))
    (check-error 'timeline (lambda () (timeline-compose-certificate timeline windows)))))

(test "indexed profile visits only bounded overlap candidates"
  (let* ((raw (append-map (lambda (i)
                            (list (list 'a (* i 2) (+ (* i 2) 1))
                                  (list 'b (* i 3) (+ (* i 3) 1))))
                          (iota 1024)))
         (timeline (make-timeline raw)))
    (for-each
     (lambda (i)
       (let* ((a (* i 2)) (lo (+ a 1/4)) (hi (+ a 3/2))
              (result (timeline-source-profile-with-work timeline 'a lo hi)))
         (check-equal (list (list lo (+ a 1) 1) (list (+ a 1) hi 0)) (car result))
         (check-equal #t (< (cadr result) 30))))
     (iota 1024))
    (check-equal '(((0 1 0)) 0) (timeline-source-profile-with-work timeline 'absent 0 1))
    (check-equal '(() 0) (timeline-source-profile-with-work timeline 'a 1 1))
    (format #t "Sparse profile: ~a visited nodes for 2048 runs.~%"
            (cadr (timeline-source-profile-with-work timeline 'a 1001/2 1003/2))))
  (let* ((timeline (make-timeline (map (lambda (_) '(x 0 1)) (iota 256))))
         (result (timeline-source-profile-with-work timeline 'x 1/4 3/4)))
    (check-equal '((1/4 3/4 256)) (car result))
    (check-equal 256 (cadr result))))

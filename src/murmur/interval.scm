;;; Canonical half-open intervals. Adjacent spans merge because they leave no
;;; safe sample between them. Empty spans disappear during normalization.
(define-module (murmur interval)
  #:use-module (murmur error)
  #:use-module ((srfi srfi-1) #:select (filter fold any every))
  #:export (span span-start span-end span-length span-empty? span-contains?
            span-intersect spans-normalize spans-union spans-intersect
            spans-subtract spans-complement spans-measure spans-member?
            spans-clip spans-expand spans-depth-profile))

(define (span start end)
  (ensure (and (finite-real? start) (finite-real? end) (<= 0 start end))
          'interval "invalid half-open interval" start end)
  (cons start end))
(define span-start car)
(define span-end cdr)
(define (span-length s) (- (cdr s) (car s)))
(define (span-empty? s) (= (car s) (cdr s)))
(define (span-contains? s point)
  (and (<= (car s) point) (< point (cdr s))))

(define (span-intersect a b)
  (let ((lo (max (car a) (car b))) (hi (min (cdr a) (cdr b))))
    (and (< lo hi) (span lo hi))))

(define (spans-normalize spans)
  (let loop ((rest (sort (filter (lambda (s) (not (span-empty? s))) spans)
                          (lambda (a b) (< (car a) (car b)))))
             (out '()))
    (cond
     ((null? rest) (reverse out))
     ((and (pair? out) (<= (caar rest) (cdar out)))
      (loop (cdr rest) (cons (span (caar out) (max (cdar out) (cdar rest))) (cdr out))))
     (else (loop (cdr rest) (cons (car rest) out))))))

(define (spans-union a b) (spans-normalize (append a b)))

(define (spans-intersect a b)
  (let loop ((a (spans-normalize a)) (b (spans-normalize b)) (out '()))
    (if (or (null? a) (null? b)) (reverse out)
        (let ((hit (span-intersect (car a) (car b))))
          (if (< (cdar a) (cdar b))
              (loop (cdr a) b (if hit (cons hit out) out))
              (loop a (cdr b) (if hit (cons hit out) out)))))))

(define (spans-subtract a b)
  ;; Walk both normalized lists once. Keep a cut that extends into the next
  ;; source span, but never look again at cuts entirely behind the cursor.
  (let loop ((sources (spans-normalize a))
             (cuts (spans-normalize b))
             (out '()))
    (cond
     ((null? sources) (reverse out))
     ((null? cuts) (append (reverse out) sources))
     (else
      (let ((source (car sources)) (cut (car cuts)))
        (cond
         ((<= (cdr cut) (car source)) (loop sources (cdr cuts) out))
         ((<= (cdr source) (car cut)) (loop (cdr sources) cuts (cons source out)))
         (else
          (let ((out (if (< (car source) (car cut))
                         (cons (span (car source) (car cut)) out)
                         out)))
            (if (>= (cdr cut) (cdr source))
                (loop (cdr sources) cuts out)
                (loop (cons (span (cdr cut) (cdr source)) (cdr sources))
                      (cdr cuts) out))))))))))

(define (spans-complement spans length)
  (spans-subtract (list (span 0 length)) spans))
(define (spans-measure spans)
  (fold (lambda (s total) (+ total (span-length s))) 0 (spans-normalize spans)))
(define (spans-member? spans point)
  (any (lambda (s) (span-contains? s point)) spans))
(define (spans-clip spans bound)
  (spans-intersect spans (list bound)))
(define (spans-expand spans guard length)
  (ensure (and (finite-real? guard) (>= guard 0)) 'interval "negative guard")
  (spans-normalize
   (map (lambda (s) (span (max 0 (- (car s) guard))
                         (min length (+ (cdr s) guard))))
        (spans-clip spans (span 0 length)))))

;;; Preserve multiplicity rather than normalize away repeated source hulls.
;;; The profile partitions the bounding span, including zero-depth gaps.
;;; Equal-depth adjacent intervals coalesce. An empty input gives no rows.
(define (spans-depth-profile spans)
  (ensure (and (list? spans)
               (every (lambda (s)
                        (and (pair? s) (exact-integer? (car s)) (exact-integer? (cdr s))
                             (<= 0 (car s) (cdr s)))) spans))
          'interval "expected exact integer spans")
  (let ((events
         (sort (fold (lambda (s out)
                       (if (span-empty? s) out
                           (cons (cons (car s) 1) (cons (cons (cdr s) -1) out))))
                     '() spans)
               (lambda (a b) (< (car a) (car b))))))
    (define (extend out lo hi depth)
      (cond ((= lo hi) out)
            ((and (pair? out) (= (cadar out) lo) (= (caddar out) depth))
             (cons (list (caar out) hi depth) (cdr out)))
            (else (cons (list lo hi depth) out))))
    (if (null? events) '()
        (let sweep ((rest events) (previous (caar events)) (depth 0) (out '()))
          (if (null? rest)
              (begin (ensure (= depth 0) 'interval "unbalanced depth profile")
                     (reverse out))
              (let ((at (caar rest)))
                (let group ((remaining rest) (delta 0))
                  (if (and (pair? remaining) (= (caar remaining) at))
                      (group (cdr remaining) (+ delta (cdar remaining)))
                      (sweep remaining at (+ depth delta)
                             (extend out previous at depth))))))))))

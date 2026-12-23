(in-package #:hypomnema)

;; Destinations must also be safe inside terminal OSC 8 control sequences.
(defun web-url-p (url)
  (and (stringp url)
       (not (some (lambda (c) (or (member (sb-unicode:general-category c)
                                         '(:cc :cf :zs :zl :zp))
                                 (find c "<>\"\\[]`"))) url))
       (multiple-value-bind (matched groups)
           (cl-ppcre:scan-to-strings
            "(?i)^https?://([^/@:?#]+)(?::([0-9]{1,5}))?(?:[/?#].*)?\\z" url)
         (and matched
              (every (lambda (label)
                       (and (plusp (length label))
                            (every (lambda (c) (or (alphanumericp c) (char= c #\-))) label)))
                     (uiop:split-string (aref groups 0) :separator '(#\.)))
              (or (null (aref groups 1)) (<= 1 (parse-integer (aref groups 1)) 65535))))))

(defun web-reference (url &optional label)
  (unless (web-url-p url) (error "Use an http:// or https:// web address."))
  (when (and label (or (find #\[ label) (find #\] label)))
    (error "Use a label without square brackets."))
  (format nil "[[~A]~@[[~A]~]]" url (unless (or (null label) (equal label "")) (single-line label))))

(defun block-content (block)
  (let ((text (source block)))
    (typecase block
      (heading (subseq text (1+ (depth block))))
      (check-item (string-left-trim " " (subseq text (+ 2 (marker block)))))
      (t text))))

(defun block-word-count (blocks)
  (loop for block in blocks sum (cl-ppcre:count-matches "\\S+" (block-content block))))

(defstruct (inline-run (:conc-name run-) (:constructor run (kind text start end &optional url)))
  kind text start end url)

(defun bare-url-end (text start end)
  ;; Retain balanced parentheses in paths such as Wikipedia article names.
  (let ((balance (- (count #\) text :start start :end end) (count #\( text :start start :end end))))
    (loop while (> end start) for c = (char text (1- end))
          do (cond ((find c ".,;:!?'\"}") (decf end))
                   ((and (char= c #\)) (plusp balance)) (decf balance) (decf end))
                   (t (return))))
    end))

(defun plain-runs (text offset)
  (let ((previous 0) runs)
    (flet ((plain (end)
             (when (< previous end)
               (push (run :plain (subseq text previous end) (+ offset previous) (+ offset end)) runs))))
      (cl-ppcre:do-matches (start end "(?i)\\bhttps?://[^\\s<>\"`\\[\\]]+" text)
        (let* ((stop (bare-url-end text start end)) (url (subseq text start stop)))
          (when (web-url-p url)
            (plain start)
            (push (run :link url (+ offset start) (+ offset stop) url) runs)
            (setf previous stop))))
      (plain (length text))
      (nreverse runs))))

(defun node-run (node spelling start end)
  (typecase node
    (organon:inline-link
     (let ((url (organon:inline-link-url node)) (label (organon:inline-link-description node)))
       (if (web-url-p url)
           (run :link (if (equal label "") url label) start end url)
           (run :plain spelling start end))))
    (organon:inline-bold (run :bold (organon:inline-bold-content node) start end))
    (organon:inline-italic (run :italic (organon:inline-italic-content node) start end))
    (organon:inline-strike (run :strike (organon:inline-strike-content node) start end))
    (organon:inline-code (run :code (organon:inline-code-content node) start end))
    (organon:inline-verbatim (run :code (organon:inline-verbatim-content node) start end))
    (t (run :plain spelling start end))))

(defun inline-runs (block &optional (text (block-content block)))
  "Project a line without rewriting it. Offsets refer to TEXT, not rendered labels."
  (flet ((literal () (list (run :plain text 0 (length text)))))
    (when (typep block 'literal-block) (return-from inline-runs (literal)))
    (loop with pos = 0 for node in (organon:parse-inline text)
          for start = pos
          for spelling = (organon:emit-inline (list node))
          ;; Organon canonicalises [[url][url]] to [[url]] when emitting.
          for close = (and (organon:inline-link-p node) (search "]]" text :start2 start))
          for end = (if close (+ 2 close) (+ start (length spelling)))
          do (unless (and (<= end (length text))
                          (or close (string= text spelling :start1 start :end1 end)))
               (return (literal)))
             (setf pos end)
          append (if (organon:inline-text-p node) (plain-runs spelling start)
                     (list (node-run node (subseq text start end) start end))))))

(defun web-links (note)
  (loop for block in (blocks note)
        append (remove-if-not #'run-url (inline-runs block))))

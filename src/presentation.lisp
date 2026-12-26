(defpackage #:hypomnema.presentation
  (:use #:cl #:hypomnema)
  (:export #:object #:block-data #:presentation-blocks #:preview-line))

(in-package #:hypomnema.presentation)

(defun object (&rest fields)
  (let ((result (make-hash-table :test #'equal)))
    (loop for (key value) on fields by #'cddr do (setf (gethash key result) value))
    result))

(defun wiki-target (url notes)
  (cond ((cl-ppcre:scan "^hypo:[1-9][0-9]*(#[0-9]+)?\\z" url)
         (find (parse-integer url :start 5 :end (position #\# url)) notes :key #'id))
        ((not (find #\: url))
         (let ((matches (remove-if-not (lambda (n) (string-equal url (title n))) notes)))
           (when (= 1 (length matches)) (first matches))))))

(defun run-data (run text notes)
  (let* ((raw (subseq text (run-start run) (run-end run)))
         (link (and (eq :plain (run-kind run)) (uiop:string-prefix-p "[[" raw)
                    (first (organon:parse-inline raw))))
         (url (and (organon:inline-link-p link) (organon:inline-link-url link)))
         (target (and url (wiki-target url notes))))
    (cond
      (target
        (object "kind" "wiki" "target" (id target) "url" (title target)
                "anchor" (let ((hash (and (uiop:string-prefix-p "hypo:" url) (position #\# url))))
                           (if hash (parse-integer url :start (1+ hash)) 0))
                "destination" url "spelling" raw
                "text" (if (equal url (organon:inline-link-description link))
                           (title target) (organon:inline-link-description link))))
      ((and url (uiop:string-prefix-p "file:" url) (> (length url) 5))
       (let ((path (subseq url (if (uiop:string-prefix-p "file:///" url) 7 5)))
             (label (organon:inline-link-description link)))
         (object "kind" "file" "destination" url "url" path "spelling" raw
                 "text" (if (or (equal url label) (equal label "")) path label))))
      (t (object "kind" (string-downcase (run-kind run)) "text" (run-text run)
                 "spelling" raw "url" (or (run-url run) ""))))))

(defun styled-runs (block runs text notes &optional (marks ""))
  ;; Organon returns the contents of an emphasis span as text. Reuse its
  ;; parser inside distinct emphasis markers, never inside links or code.
  (loop for run in runs
        for kind = (run-kind run)
        for inside = (run-text run)
        for marker = (case kind (:bold #\*) (:italic #\/) (:strike #\+))
        if (and marker (not (find marker marks)) (plusp (length inside)))
          append (styled-runs block (inline-runs block inside) inside nil
                              (concatenate 'string marks (string marker)))
        else collect
          (let ((data (run-data run text notes)))
            (when (plusp (length marks))
              (setf (gethash "marks" data) marks)
              ;; Avoid introducing links or duplicate delimiters merely
              ;; because text inside a styled span looks like another run.
              (unless (eq kind :code)
                (setf (gethash "kind" data) "plain"
                      (gethash "text" data) (gethash "spelling" data))))
            data)))

(defun block-data (block &optional notes)
  (let* ((text (block-content block)) (runs (inline-runs block text))
         (data (object "id" (id block) "kind" "plain" "text" text
                       "prefix" (subseq (source block) 0 (- (length (source block)) (length text))))))
    (when (and (not (typep block 'hypomnema::literal-block))
               (or (search "[[" text)
                   (some (lambda (run) (not (eq (run-kind run) :plain))) runs)))
      (setf (gethash "runs" data) (coerce (styled-runs block runs text notes) 'vector)))
    (typecase block
      (hypomnema::literal-block (setf (gethash "literal" data) 1))
      (heading (setf (gethash "kind" data) "heading" (gethash "depth" data) (depth block)))
      (check-item (setf (gethash "kind" data) "check"
                        (gethash "checked" data) (if (checked-p block) 1 0))))
    data))

(defun table-line (row)
  (when (and (equal (gethash "kind" row) "plain") (not (gethash "literal" row)))
    (let ((text (string-trim '(#\Space #\Tab #\Return) (gethash "text" row))))
      (when (and (> (length text) 1) (char= #\| (char text 0))) text))))

(defun present-table (rows start end notes)
  ;; Keep one block per line, including rules, so passage links and editing
  ;; retain the same IDs. Share column proportions across virtualised rows.
  (let ((columns 0) (header-end nil))
    (loop for i from start below end for row = (aref rows i)
          for text = (table-line row)
          do (cond
               ((cl-ppcre:scan "^\\|-[-+|]*$" text)
                (unless header-end (setf header-end i))
                (remhash "runs" row)
                (setf (gethash "tableRule" row) 1))
               (t
                (let* ((stop (if (char= #\| (char text (1- (length text))))
                                 (1- (length text)) (length text)))
                       (parts (uiop:split-string (subseq text 1 stop) :separator '(#\|))))
                  (setf columns (max columns (length parts))
                        (gethash "cells" row)
                        (map 'vector
                             (lambda (part)
                               (let ((cell (string-trim '(#\Space #\Tab) part)))
                                 (coerce (styled-runs nil (inline-runs nil cell) cell notes) 'vector)))
                             parts))))))
    (let ((weights (make-array columns :initial-element 12)))
      (loop for i from start below end for row = (aref rows i)
            ;; A rule needs separator positions, but it has no renderable cells.
            do (setf (gethash (if (gethash "tableRule" row) "ruleColumns" "columns") row) weights)
            when (gethash "cells" row) do
              (when (and header-end (< i header-end)) (setf (gethash "tableHeader" row) 1))
              (loop for cell across (gethash "cells" row) for j from 0
                    for size = (loop for run across cell sum (length (gethash "text" run)))
                    do (setf (aref weights j) (max (aref weights j) (min 32 size))))))))

(defun presentation-blocks (blocks notes)
  ;; Keep every source line and ID for editing. Only decorate a literal
  ;; region once its matching end is known, including for unknown blocks.
  (let ((rows (map 'vector (lambda (b) (block-data b notes)) blocks))
        (begin nil) (kind nil) (end nil))
    (loop for row across rows for i from 0
          for line = (string-trim '(#\Space #\Tab #\Return) (gethash "text" row))
          do (cond
               (begin
                (when (string-equal line end)
                  (when (member kind '("quote" "src") :test #'equal)
                    (loop for j from begin to i do (setf (gethash "region" (aref rows j)) kind))
                    (setf (gethash "edge" (aref rows begin)) "open"
                          (gethash "edge" row) "close"))
                  (setf begin nil)))
               ((gethash "literal" row)
                (cl-ppcre:register-groups-bind (name language)
                    ("(?i)^#\\+begin_([a-z0-9_-]+)(?:\\s+([a-z0-9_+.-]+))?" line)
                  (setf kind (string-downcase name) begin i end (concatenate 'string "#+end_" kind))
                  (when (and (equal kind "src") language)
                    (setf (gethash "language" row) language))))
               ((and (equal (gethash "kind" row) "plain") (cl-ppcre:scan "^-{5,}$" line))
                (setf (gethash "rule" row) 1))))
    (loop with end = 0
          for start = (position-if #'table-line rows :start end) while start
          do (setf end (or (position-if-not #'table-line rows :start start) (length rows)))
             (present-table rows start end notes))
    rows))

(defun preview-line (block &optional notes)
  (let ((text (block-content block)))
    (if (and (search "[[" text) (not (typep block 'hypomnema::literal-block)))
        (with-output-to-string (out)
          (dolist (run (inline-runs block))
            (let ((data (run-data run text notes)))
              (write-string (gethash "text" data) out))))
        text)))

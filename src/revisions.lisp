(in-package #:hypomnema)

(defun json (value)
  (with-output-to-string (out) (yason:encode value out)))

(defun write-private (book path text)
  (let* ((key (notebook-key book))
         (bytes (babel:string-to-octets text :encoding :utf-8))
         (tmp (format nil "~A.~D.tmp" path (sb-posix:getpid))))
    (with-open-file (out tmp :direction :output :if-exists :error
                             :element-type '(unsigned-byte 8))
      (sb-posix:chmod tmp #o600)
      (write-sequence (if key (kairos/crypto:encrypt bytes key) bytes) out)
      (finish-output out)
      (sb-posix:fsync (sb-sys:fd-stream-fd out)))
    (uiop:rename-file-overwriting-target tmp path)))

(defun file-bytes (path &optional limit)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((size (file-length in)))
      (when (and limit (> size limit)) (error "File exceeds ~D bytes." limit))
      (let ((bytes (make-array size :element-type '(unsigned-byte 8))))
        (unless (= (read-sequence bytes in) size) (error "Incomplete read."))
        bytes))))

(defun read-private (book path)
  (let ((key (notebook-key book)) (bytes (file-bytes path)))
    (babel:octets-to-string (if key (kairos/crypto:decrypt bytes key) bytes) :encoding :utf-8)))

(sb-alien:define-alien-routine ("flock" file-lock) sb-alien:int
  (fd sb-alien:int) (op sb-alien:int))

(defmacro with-local-lock ((path) &body body)
  `(with-open-file (lock ,path :direction :output :if-exists :append :if-does-not-exist :create)
     (unless (zerop (file-lock (sb-sys:fd-stream-fd lock) 6))
       (error "Already open in another session."))
     ,@body))

(defun draft-path (book note)
  (format nil "~A.~D.draft" (notebook-path book) (id note)))

(defun recover-copy (book note)
  (let ((path (draft-path book note)))
    (with-local-lock ((format nil "~A.lock" path))
      (destructuring-bind (basis rows) (yason:parse (read-private book path))
        (let ((copy (create-note book (format nil "Recovered b~D: ~A" basis (title note))
                                 :text (format nil "~{~A~^~%~}" (mapcar #'second rows)))))
          (delete-file path)
          copy)))))

(defun block-rows (note)
  (loop for block in (blocks note) collect (list (id block) (source block))))

(defun revision-lines (current rows &optional historical)
  ;; A row is (existing-id-or-nil text). Moving a row only changes its ordinal.
  (let ((old (make-hash-table)) (used (make-hash-table)) (facts nil))
    (loop for b in (blocks current) for i from 0 do (setf (gethash (id b) old) (cons i b)))
    (loop for (key text) in rows for i from 0
          for prior = (gethash key old)
          do (unless (and (stringp text) (not (find #\Newline text)))
               (error "Expected a single source line."))
             (when key
               (unless (and (not (gethash key used))
                            (or prior (and historical (find key (blocks historical) :key #'id))))
                 (error "Invalid or duplicate block ID."))
               (setf (gethash key used) t))
             (let ((target (or key (gensym "LINE"))))
               (unless prior (push (d:make-datom target :line/note (id current)) facts))
               (unless (eql i (car prior)) (push (d:make-datom target :line/ordinal i) facts))
               (unless (and prior (equal text (source (cdr prior))))
                 (push (d:make-datom target :line/text text) facts))))
    (loop for b in (blocks current) unless (gethash (id b) used)
          do (push (d:make-datom (id b) :line/note (id current) 0 nil) facts))
    (nreverse facts)))

(defmethod save-document ((book notebook) (note document) rows)
  (change-note book note (lambda (current) (revision-lines current rows))))

(defun source-rows (note text)
  ;; Reserve exact matches first, including moves and repeated lines. Reuse
  ;; an unmatched line at the same position for an in-place text edit.
  (let ((by-text (make-hash-table :test 'equal)) (used (make-hash-table)))
    (dolist (b (reverse (blocks note)))
      (push (id b) (gethash (source b) by-text)))
    (let ((rows (loop for line in (unless (equal text "") (lines text))
                      for key = (pop (gethash line by-text))
                      when key do (setf (gethash key used) t)
                      collect (list key line))))
      (loop for row in rows for prior in (blocks note)
            unless (or (first row) (gethash (id prior) used))
              do (setf (first row) (id prior)))
      rows)))

(defun save-ordered-source (book note title text ids)
  (single-line title)
  (change-note book note
    (lambda (current)
      (append (unless (equal title (title current))
                (list (d:make-datom (id current) :note/title title)))
              (cond (ids
                     (let ((lines (lines text)))
                       (unless (= (length ids) (length lines) (length (blocks current)))
                         (error "Incomplete block order."))
                       (revision-lines current (mapcar #'list ids lines))))
                    ((not (equal text (source current)))
                     (revision-lines current (source-rows current text))))))))

(defmethod save-source ((book notebook) (note document) title text)
  (save-ordered-source book note title text nil))

(defmethod restore-revision ((book notebook) (note document) basis)
  (let ((past (find-note book (id note) :basis basis)))
    (change-note book note
      (lambda (current)
        (append (revision-lines current (block-rows past) past)
                ;; Restoring the editable note must never reopen an approval.
                (property-changes (id current) (properties current)
                  (remove-if (lambda (p) (uiop:string-prefix-p "request/" (first p)))
                             (append (properties past)
                                     (loop for (name) in (properties current)
                                           unless (property past name) collect (list name nil)))))
                (unless (equal (title current) (title past))
                  (list (d:make-datom (id current) :note/title (title past))))
                (unless (equal (scheduled current) (scheduled past))
                  (list (d:make-datom (id current) :note/day (or (scheduled past) "")))))))))

(in-package #:hypomnema)

(defun reference-text (value &optional (limit 4096))
  (unless (and (stringp value) (<= 1 (length value) limit)
               (every (lambda (c) (not (member (sb-unicode:general-category c) '(:cc :cf :zl :zp)))) value)
               (not (cl-ppcre:scan "^\\s*$" value)))
    (error "Expected one plain line of up to ~D characters." limit))
  value)

(defun mnemosyne-catalog (input)
  "Read one local references-json stream. Never open a register or run a scanner."
  (let ((rows (yason:parse input :json-nulls-as-keyword t))
        (seen (make-hash-table)))
    (when (peek-char t input nil) (error "Unexpected data after the project list."))
    (flet ((check-id (key)
             (unless (and (typep key '(integer 1)) (not (gethash key seen)))
               (error "Invalid or duplicate Mnemosyne ID."))
             (setf (gethash key seen) t)))
      (loop for row in rows collect
        (destructuring-bind (name path project decisions) row
          (check-id project)
          (unless (uiop:string-prefix-p "/" (reference-text path))
            (error "Expected an absolute project directory."))
          (dolist (pair decisions)
            (destructuring-bind (label entry) pair
              (check-id entry)
              (unless (cl-ppcre:scan "^ADR [0-9]+\\z" (reference-text label 32))
                (error "Expected an ADR label."))))
          ;; Drop the checkout path before the selection reaches a notebook.
          (list project (reference-text name 512) decisions))))))

(defun mnemosyne-reference (catalog project &optional decision)
  (destructuring-bind (key name decisions)
      (or (assoc project catalog) (error "No such project in this register."))
    (if decision
        (let ((label (first (find decision decisions :key #'second))))
          (unless label (error "No such decision for this project."))
          (list (format nil "dev/decision/~D/~D" key decision)
                (format nil "Mnemosyne #~D: ~A / ~A (#~D)" key name label decision)))
        (list (format nil "dev/project/~D" key) (format nil "Mnemosyne #~D: ~A" key name)))))

(defun sextant-location (path line column)
  (unless (and (uiop:string-prefix-p "/" (reference-text path))
               (not (uiop:string-suffix-p path "/"))
               (typep line '(integer 1)) (typep column '(integer 1)))
    (error "Supply an absolute source path and one-based line and column."))
  (list "dev/sextant" (format nil "Sextant ~A:~D:~D" path line column)))

(defun caline-excerpt (text)
  ;; Caline Secure's Copy message with source format. Keep it inert, not Org.
  (unless (cl-ppcre:scan
           "^IRC .+ #[^\\s,]+ \\| [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}Z \\| <[^\\s<>]+> \\S.*\\z"
           (reference-text text 12000))
    (error "Use Copy message with source on one Caline channel message."))
  (list "dev/caline" text))

(defun development-links (note)
  (sort (loop for entry in (properties note)
              when (uiop:string-prefix-p "dev/" (first entry)) collect entry)
        #'< :key #'third))

(defun link-development (book note reference)
  (destructuring-bind (key text) reference
    (unless (uiop:string-prefix-p "dev/" key) (error "Expected a development reference."))
    (reference-text text 12000)
    (when (member key '("dev/sextant" "dev/caline") :test #'equal)
      (setf key (or (first (find text (development-links note) :test #'equal :key #'second))
                    ;; A current-state copy can restart the revision sequence.
                    (loop for n from (revision note) for candidate = (format nil "~A/~D" key n)
                          unless (property note candidate) return candidate))))
    (update-properties book note (list key text))))

(defun unlink-development (book note link-id)
  (let ((entry (find link-id (development-links note) :key #'third)))
    (unless entry (error "Choose a reference belonging to this note."))
    (update-properties book note (list (first entry) nil))))

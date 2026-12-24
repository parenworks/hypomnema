(in-package #:hypomnema)

(defun records (book &key basis)
  (with-store (writer view book)
    (snapshot-items (at-basis view basis) t)))

(defun find-record (book key &key basis)
  (with-store (writer view book)
    (materialize (at-basis view basis) key t)))

(defun record-history (book key) (item-history book key t))
(defun record-kind (record) (property record "type"))

(defun record-schema (kind)
  (or (hypomnema.extensions:find-record-type kind)
      (error "Unknown record type ~A. Check your extensions." kind)))

(defun record-field (kind name)
  (or (assoc name (hypomnema.extensions:schema-fields (record-schema kind)) :test #'equal)
      (error "Unknown ~A field: ~A." kind name)))

;; Store each scalar's original type with its value. Reading old revisions
;; and exporting records must not require an extension file.
(defun record-fields (record)
  (loop for (key text) in (properties record)
        when (uiop:string-prefix-p "field/" key)
          collect (destructuring-bind (prefix name kind) (uiop:split-string key :separator "/")
                    (declare (ignore prefix))
                    (list name kind text))))

(defun record-value (record name)
  (let ((field (assoc name (record-fields record) :test #'equal)))
    (when field
      (let ((kind (second field)) (text (third field)))
        (values (cond ((equal kind "integer") (parse-integer text))
                      ((equal kind "boolean") (equal text "true"))
                      (t text))
                t)))))

(defparameter *work-categories* '("task" "milestone" "deliverable" "risk" "decision"))
(defparameter *work-states* '("ready" "doing" "done"))

(defun scalar-change (kind name text)
  (let ((type (second (record-field kind name))))
    (when (eq type :relation) (error "Use a relationship, not a property."))
    (when text
      (reference-text text)
      (when (equal kind "work-item")
        (let ((choices (cond ((equal name "category") *work-categories*)
                             ((equal name "state") *work-states*))))
          (when (and choices (not (member text choices :test #'equal)))
            (error "Choose ~{~A~^, ~}." choices))))
      (ecase type
        (:text)
        (:date (valid-date text))
        (:integer (unless (cl-ppcre:scan "^-?[0-9]+\\z" text) (error "Expected an integer.")))
        (:boolean (unless (member text '("true" "false") :test #'equal)
                    (error "Expected true or false.")))))
    (list (format nil "field/~A/~A" name (string-downcase type)) text)))

(defun record-facts (view kind title fields &optional project extra)
  (record-schema kind)
  (single-line title)
  (unless (= (length fields) (length (remove-duplicates fields :key #'first :test #'equal)))
    (error "Duplicate field."))
  (let ((values (loop for (name text) in fields collect (scalar-change kind name text))))
    (when project
      (check-type project (integer 1))
      (unless (and (equal kind "work-item") (equal "project" (record-kind (materialize view project t))))
        (error "Choose a project."))
      (push (list (format nil "link/project/~D" project) "yes") values))
    (append (list (d:make-datom :record :note/kind "record")
                  (d:make-datom :record :note/title title)
                  (d:make-datom :record :note/previous 0)
                  (d:make-datom :record :note/revision (1+ (tx:basis-tx-id view))))
            (property-changes :record nil (list* (list "type" kind) (append values extra))))))

(defun insert-record (book kind title fields &optional project)
  (with-store (writer view book)
    (multiple-value-bind (next ids)
        (tx:transact writer (record-facts view kind title fields project))
      (materialize next (cdr (assoc :record ids)) t))))

(defun create-record (book kind title &optional fields)
  (insert-record book kind title fields))

(defun change-record (book record function)
  (check-type record typed-record)
  (change-item book record function t))

(defun record-title-change (current title)
  (unless (equal (title current) (single-line title))
    (list (d:make-datom (id current) :note/title title))))

(defun rename-record (book record title)
  (change-record book record
    (lambda (current view)
      (declare (ignore view))
      (record-title-change current title))))

(defun record-links (record &optional name)
  (loop for (key) in (properties record)
        when (uiop:string-prefix-p "link/" key)
          append (destructuring-bind (prefix role target) (uiop:split-string key :separator "/")
                   (declare (ignore prefix))
                   (when (or (not name) (equal name role))
                     (list (list role (parse-integer target)))))))

(defun prerequisites (row)
  (mapcar #'second (record-links row "depends-on")))

(defun finished-p (row)
  (equal "done" (record-value row "state")))

(defun check-prerequisites (view row targets finishing)
  ;; Check the writer's snapshot, including dependencies outside the visible project.
  (let ((pending (copy-list targets)) (seen (make-hash-table)))
    (loop while pending for key = (pop pending) do
      (when (= key (id row)) (error "This dependency would create a cycle."))
      (unless (gethash key seen)
        (setf (gethash key seen) t)
        (let ((item (materialize view key t)))
          (when (and finishing (member key targets) (not (finished-p item)))
            (error "Finish prerequisite #~D first." key))
          (dolist (next (prerequisites item)) (push next pending)))))))

(defun set-record-value (book record name text)
  (change-record book record
    (lambda (current view)
      (let* ((change (scalar-change (record-kind current) name text))
             (old (assoc name (record-fields current) :test #'equal)))
        (when (and old (not (property current (first change))))
          (error "This field's type changed. Restore the original schema before editing."))
        (when (and (equal "work-item" (record-kind current)) (equal name "state") (equal text "done"))
          (check-prerequisites view current (prerequisites current) t))
        (property-changes (id current) (properties current) (list change))))))

(defun record-documents (record notes)
  (loop for (nil key) in (record-links record "document")
        for note = (find key notes :key #'id) when note collect note))

(defun set-record-link (book record role target present)
  (check-type target (integer 1))
  (change-record book record
    (lambda (current view)
      (let ((key (format nil "link/~A/~D" role target)))
        (cond ((not present)
               (unless (property current key) (error "No such relationship.")))
              ((equal role "document") (materialize view target))
              (t
               (let ((kind (third (record-field (record-kind current) role))))
                 (unless (and kind (/= target (id current))
                              (equal kind (record-kind (materialize view target t))))
                   (error "Choose another record of the declared target type.")))
               (when (and (equal "work-item" (record-kind current)) (equal role "depends-on"))
                 (check-prerequisites view current (list target) (finished-p current)))))
        (property-changes (id current) (properties current) (list (list key (when present "yes"))))))))

(defun restore-record (book record basis)
  (change-record book record
    (lambda (current view)
      (let* ((key (id current)) (past (materialize (at-basis view basis) key t)))
        (when (equal "work-item" (record-kind past))
          (check-prerequisites view past (prerequisites past) (finished-p past)))
        (append (record-title-change current (title past))
                (property-changes key (properties current)
                  (append (properties past)
                          (loop for (name) in (properties current)
                                unless (property past name) collect (list name nil)))))))))

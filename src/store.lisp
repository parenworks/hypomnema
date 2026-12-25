(in-package #:hypomnema)

(defun schema ()
  (kairos:defschema
    (:note/title :db.type/string)
    (:note/kind :db.type/string)
    (:note/revision :db.type/integer)
    (:note/previous :db.type/integer)
    (:note/day :db.type/string)
    (:line/note :db.type/ref)
    (:line/ordinal :db.type/integer)
    (:line/text :db.type/string)))

(defun open-store (book)
  ;; All clients briefly take the writer lock, even for a snapshot. Retry
  ;; acquisition only, before invoking any caller or submitting any facts.
  (loop for attempt from 0
        do (handler-case
               (return (kairos/checkpoint:make-transactor-with-checkpoint
                        (notebook-path book) :schema (schema) :encryption-key (notebook-key book)))
             (kairos/storage/wal::writer-busy (condition)
               (when (= attempt 6) (error condition))
               (sleep (* 0.015 (1+ attempt)))))))

(defmacro with-store ((writer view book) &body body)
  `(let* ((,writer (open-store ,book))
          (,view (tx:transactor-db ,writer)))
     (unwind-protect (progn ,@body)
       (kairos/storage/wal:wal-close (tx:transactor-wal ,writer)))))

(defun at-basis (view basis)
  (cond ((null basis) view)
        ((<= 0 basis (tx:basis-tx-id view)) (tx:db-as-of view basis))
        (t (error "No such notebook version: b~D." basis))))

;; Linked properties have no line ordinal. Global settings use owner 0.
(defun global-properties (view)
  (loop for ref in (tx:view-lookup-value view :note/kind "properties/0")
        for record = (tx:view-pull view (d:datom-e ref))
        collect (list (getf record :note/title) (getf record :line/text) (d:datom-e ref))))

(defun property (note name)
  (second (assoc name (properties note) :test #'equal)))

(defun property-changes (key old changes)
  (loop for (name value) in changes for entry = (assoc name old :test #'equal)
        unless (equal (second entry) value)
          append (cond ((not value) (list (d:make-datom (third entry) :note/kind "retired")))
                       (entry (list (d:make-datom (third entry) :line/text value)))
                       (t (let ((target (gensym "PROPERTY")))
                            (append (list (d:make-datom target :note/kind (if (eql key 0) "properties/0" "property"))
                                          (d:make-datom target :note/title name)
                                          (d:make-datom target :line/text value))
                                    (unless (eql key 0) (list (d:make-datom target :line/note key)))))))))

(defun materialize (view key &optional record-p include-trash)
  (let* ((data (tx:view-pull view key))
         (day (getf data :note/day)))
    (unless (or (equal (if record-p "record" "document") (getf data :note/kind))
                (and include-trash (not record-p) (equal "trash" (getf data :note/kind))))
      (error "No ~A #~D at this version." (if record-p "record" "note") key))
    (let ((rows nil) (props nil))
      (loop for ref in (tx:view-lookup-value view :line/note key)
            for eid = (d:datom-e ref) for line = (tx:view-pull view eid)
            do (cond ((getf line :line/ordinal)
                      (push (list eid (getf line :line/text) (getf line :line/ordinal)) rows))
                     ((equal (getf line :note/kind) "property")
                      (push (list (getf line :note/title) (getf line :line/text) eid) props))))
      (apply #'make-instance (if record-p 'typed-record 'document)
             :id key :title (getf data :note/title) :properties props
             :revision (getf data :note/revision) :previous (getf data :note/previous)
             (unless record-p
               (list :scheduled (unless (equal day "") day)
                     :blocks (classify-lines (sort rows #'< :key #'third))))))))

(defmethod find-note ((book notebook) key &key basis)
  (with-store (writer view book)
    (materialize (at-basis view basis) key)))

(defun snapshot-items (view record-p &optional query)
  (sort (loop for ref in (tx:view-lookup-value view :note/kind (if record-p "record" "document"))
              for item = (materialize view (d:datom-e ref) record-p)
              when (cond ((eq query :archived) (property item "event/archived"))
                         ((and (not record-p) (property item "event/archived")) nil)
                         (t (or (null query) (search query (title item) :test #'char-equal)
                                (search query (source item) :test #'char-equal))))
                collect item)
        #'> :key #'revision))

(defun library-snapshot (book &key basis)
  (with-store (writer current book)
    (let ((view (at-basis current basis)))
      (values (snapshot-items view nil) (snapshot-items view t) (module-events view)))))

(defmethod documents ((book notebook) &key query basis)
  (with-store (writer view book)
    (snapshot-items (at-basis view basis) nil query)))

(defun trash-items (view)
  (sort (loop for ref in (tx:view-lookup-value view :note/kind "trash")
              collect (materialize view (d:datom-e ref) nil t))
        #'> :key #'revision))

(defun trashed-notes (book)
  (with-store (writer view book) (trash-items view)))

(defun targets (note all)
  (remove-duplicates
   (append (links note)
           (loop for key in (cons "request/contact" *directory-links*)
                 for value = (property note key)
                 when value collect (parse-integer value))
           (loop for (key) in (properties note)
                 when (cl-ppcre:scan "^topic/[0-9]+\\z" key)
                   collect (parse-integer key :start 6))
           (loop for url in (link-urls note)
                 for match = (unless (web-url-p url)
                               (remove-if-not (lambda (n) (string-equal (title n) url)) all))
                 when (= 1 (length match)) collect (id (first match))))))

(defmethod backlinks ((book notebook) (target document) &key basis)
  (let ((all (documents book :basis basis)))
    (remove-if-not (lambda (note) (member (id target) (targets note all))) all)))

(defun item-history (book key record-p)
  (with-store (writer view book)
    (loop for note = (materialize view key record-p t)
            then (materialize (at-basis view (previous note)) key record-p t)
          collect note until (zerop (previous note)))))

(defmethod history ((book notebook) key)
  (item-history book key nil))

(defun line-facts (key start texts)
  (loop for text in texts for n from start for line = (gensym "LINE")
        append (list (d:make-datom line :line/note key)
                     (d:make-datom line :line/ordinal n)
                     (d:make-datom line :line/text text))))

(defmethod create-note ((book notebook) title &key (text "") scheduled fields)
  (single-line title)
  (valid-date scheduled)
  (with-store (writer view book)
    (insert-document writer view title text scheduled fields)))

(defun insert-document (writer view title text scheduled fields)
  (multiple-value-bind (next ids)
      (tx:transact writer
        (append (list (d:make-datom :note :note/kind "document")
                      (d:make-datom :note :note/title title)
                      (d:make-datom :note :note/day (or scheduled ""))
                      (d:make-datom :note :note/previous 0)
                      (d:make-datom :note :note/revision (1+ (tx:basis-tx-id view))))
                (when (plusp (length text)) (line-facts :note 0 (lines text)))
                (property-changes :note nil fields)))
    (materialize next (cdr (assoc :note ids)))))

(define-condition stale-edit (error) ()
  (:report "This note changed elsewhere. Reload it before editing."))

(defun change-item (book note changes record-p)
  ;; Compute changes against the persisted note, not caller-supplied block IDs.
  (with-store (writer view book)
    (let* ((key (id note)) (current (materialize view key record-p)))
      (unless (= (revision current) (revision note)) (error 'stale-edit))
      (let ((facts (funcall changes current view)))
        (if facts
            (materialize
             (tx:transact writer
               (list* (d:make-datom key :note/previous (revision current))
                      (d:make-datom key :note/revision (1+ (tx:basis-tx-id view)))
                      facts))
             key record-p)
            current)))))

(defun change-note (book note changes)
  (change-item book note (lambda (current view) (declare (ignore view)) (funcall changes current)) nil))

(defun update-properties (book note &rest changes)
  (when (some (lambda (p) (uiop:string-prefix-p "request/" (first p))) changes)
    (error "Use the request review workflow."))
  (change-note book note
    (lambda (current) (property-changes (id current) (properties current) changes))))

(defmethod rename-note ((book notebook) (note document) title)
  (single-line title)
  (change-note book note
               (lambda (current)
                 (unless (equal title (title current))
                   (list (d:make-datom (id current) :note/title title))))))

(defmethod append-text ((book notebook) (note document) text)
  (change-note book note
               (lambda (current)
                 (line-facts (id current) (length (blocks current)) (lines text)))))

(defmethod add-item ((book notebook) (note document) text)
  (append-text book note (format nil "- [ ] ~A" (single-line text))))

(defmethod link-note ((book notebook) (note document) (target document))
  (find-note book (id target))
  (append-text book note (format nil "[[hypo:~D]]" (id target))))

(defmethod edit-block ((book notebook) (note document) (block text-block) text)
  (single-line text :empty t)
  (change-note book note
               (lambda (current)
                 (let ((line (find (id block) (blocks current) :key #'id)))
                   (unless line (error "That block does not belong to the note."))
                   (unless (equal (source line) text)
                     (list (d:make-datom (id line) :line/text text)))))))

(defmethod toggle-item ((book notebook) (note document) (item check-item))
  (let ((text (copy-seq (source item))))
    (setf (char text (marker item)) (if (checked-p item) #\Space #\X))
    (edit-block book note item text)))

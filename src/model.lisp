(defpackage #:hypomnema
  (:use #:cl)
  (:local-nicknames (#:tx #:kairos/transactor) (#:d #:kairos/datom))
  (:export #:notebook #:notebook-path #:open-notebook #:document #:text-block #:heading #:check-item
           #:id #:title #:revision #:scheduled #:blocks #:source #:checked-p #:depth
           #:today #:links #:backlinks #:outline #:progress #:agenda #:documents
           #:web-url-p #:web-reference #:web-links #:inline-runs #:run-kind #:run-text
           #:run-url #:run-start #:run-end #:block-content
           #:create-note #:find-note #:history #:stale-edit #:trashed-notes #:move-to-trash #:restore-from-trash
           #:append-text #:add-item #:toggle-item #:edit-block #:rename-note
           #:schedule-note #:link-note #:save-document #:restore-revision #:block-rows #:save-source
           #:notebook-key #:write-private #:read-private #:json
           #:properties #:property #:update-properties #:toggle-flag #:daily-note
           #:organize-note #:duplicate-note #:move-collection #:search-notes #:detach-file
           #:development-links #:link-development #:unlink-development
           #:mnemosyne-catalog #:mnemosyne-reference #:sextant-location #:caline-excerpt
           #:typed-record #:record-kind #:records #:find-record #:create-record #:rename-record
           #:define-module #:module-definition #:module-plan #:module-change #:module-history
           #:module-workspace #:module-report #:module-action #:module-schemas #:module-events
           #:record-value #:set-record-value #:record-links #:set-record-link
           #:record-documents #:record-history #:restore-record #:library-snapshot
           #:add-work #:work-plan #:work-groups #:work-label #:work-scopes
           #:forecast #:read-forecast #:forecast-lines #:save-forecast
           #:read-capacity #:capacity-lines
           #:propose-request #:review-request #:request-stage #:request-work #:requests
           #:read-report #:snapshot-report #:report-lines #:read-dashboard
           #:report-definition #:report-presets #:preview-report #:report-org #:export-report
           #:retain-report #:report-register #:advance-report #:report-copy
           #:portal-grant #:portal-share #:portal-revoke #:portal-withdraw
           #:portal-register #:portal-view #:portal-review #:portal-denied
           #:topics #:ensure-topic #:topic-key #:topic-members #:topic-p #:topic-for
           #:in-topic-p #:set-topic #:topic-fields
           #:library-filter #:targets #:reference #:from-template #:save-search #:saved-searches
           #:set-plan #:plan-text #:occurs-p #:day-events #:shift-day #:weekday #:calendar-lines
           #:change-occurrence #:exceptions #:schedule-item #:item-day #:day-plan #:respond-to-reminder
           #:save-opportunity #:opportunity-p #:pipeline #:add-follow-up #:follow-ups #:follow-up-day
           #:save-contact #:contacts #:contact-kind #:related-records #:set-relationship
           #:crm-entry-p #:review-entry #:crm-projects #:project-directory #:log-contact
           #:export-calendar #:import-calendar #:reminders #:plan-summary
           #:load-key #:new-key #:backup-notebook #:verify-archive #:restore-copy
           #:attach-file #:attachments #:extract-file #:export-library #:copy-without))

(in-package #:hypomnema)

(defparameter *directory-links* '("crm/person" "crm/organisation" "crm/facility"))

(defclass notebook ()
  ((path :initarg :path :reader notebook-path)
   (key :initarg :key :initform nil :reader notebook-key)))

(defclass entity ()
  ((id :initarg :id :reader id)))

(defclass versioned-entity (entity)
  ((title :initarg :title :reader title)
   (revision :initarg :revision :reader revision)
   (previous :initarg :previous :reader previous)
   (properties :initarg :properties :initform nil :reader properties)))

(defclass typed-record (versioned-entity) ())

(defclass document (versioned-entity)
  ((scheduled :initarg :scheduled :reader scheduled)
   (blocks :initarg :blocks :reader blocks)))

(defclass text-block (entity)
  ((source :initarg :source :reader source)))

(defclass literal-block (text-block) ())

(defclass heading (text-block)
  ((depth :initarg :depth :reader depth)))

(defclass check-item (text-block)
  ((marker :initarg :marker :reader marker)))

(defmethod checked-p ((item check-item))
  (char-equal #\x (char (source item) (marker item))))

(defmethod source ((note document))
  (format nil "~{~A~^~%~}" (mapcar #'source (blocks note))))

(defmethod outline ((note document))
  (remove-if-not (lambda (b) (typep b 'heading)) (blocks note)))

(defmethod progress ((note document))
  (let ((items (remove-if-not (lambda (b) (typep b 'check-item)) (blocks note))))
    (values (count-if #'checked-p items) (length items))))

(defmethod reference ((note document) &optional block)
  (format nil "[[hypo:~D~@[#~D~]][~A]]" (id note) (and block (id block))
          (substitute #\) #\] (substitute #\( #\[ (title note)))))

(defmethod link-urls ((note document))
  (mapcar #'organon:inline-link-url (organon:find-links (organon:parse-org (source note)))))

(defmethod links ((note document))
  (remove-duplicates
   (loop for url in (link-urls note)
         when (cl-ppcre:scan "^hypo:[1-9][0-9]*(#[0-9]+)?$" url)
           collect (parse-integer url :start 5 :end (position #\# url)))))

(defun today ()
  (multiple-value-bind (s m h day month year) (decode-universal-time (get-universal-time))
    (declare (ignore s m h))
    (format nil "~4,'0D-~2,'0D-~2,'0D" year month day)))

(defun valid-date (date)
  (when date
    (unless (and (cl-ppcre:scan "^[0-9]{4}-[0-9]{2}-[0-9]{2}$" date)
                 (= (length date) 10)
                 (let* ((year (parse-integer date :end 4))
                        (month (parse-integer date :start 5 :end 7))
                        (day (parse-integer date :start 8))
                        (leap (and (zerop (mod year 4))
                                   (or (plusp (mod year 100)) (zerop (mod year 400))))))
                   (and (plusp year) (<= 1 month 12)
                        (<= 1 day (case month (2 (if leap 29 28))
                                    ((4 6 9 11) 30) (t 31))))))
      (error "Use a real calendar date in YYYY-MM-DD format.")))
  date)

(defun single-line (text &key empty)
  (unless (and (stringp text) (not (find #\Newline text)) (not (find #\Return text))
               (or empty (plusp (length (string-trim '(#\Space #\Tab) text)))))
    (error "Expected a single~:[ nonempty~;~] line of text." empty))
  text)

(defun lines (text)
  (uiop:split-string text :separator '(#\Newline)))

(defun classify-lines (rows)
  ;; Keep the original spelling even for unknown constructs or an unfinished block.
  (loop with literal-end = nil
        for (key text) in rows
        for trimmed = (string-trim '(#\Space #\Tab #\Return) text)
        for start = (unless literal-end
                      (nth-value 1 (cl-ppcre:scan-to-strings "(?i)^#\\+begin_([a-z0-9_-]+)" trimmed)))
        for stars = (or (position-if-not (lambda (c) (char= c #\*)) text) (length text))
        collect
        (flet ((plain () (make-instance 'text-block :id key :source text))
               (literal () (make-instance 'literal-block :id key :source text)))
          (cond (literal-end
                 (when (string-equal literal-end trimmed) (setf literal-end nil))
                 (literal))
                (start (setf literal-end (concatenate 'string "#+end_" (aref start 0)))
                       (literal))
                ((and (plusp stars) (< stars (length text)) (char= #\Space (char text stars)))
                 (make-instance 'heading :id key :source text :depth stars))
                ((cl-ppcre:scan "^\\s*[-+] +\\[[ Xx]\\](?:\\s|$)" text)
                 (make-instance 'check-item :id key :source text :marker (1+ (position #\[ text))))
                (t (plain))))))

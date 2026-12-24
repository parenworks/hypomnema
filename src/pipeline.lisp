(in-package #:hypomnema)

(defun opportunity-p (note)
  (property note "opportunity"))

(defun contact-kind (note)
  (property note "crm/kind"))

(defun crm-entry-p (note)
  (or (contact-kind note) (opportunity-p note)))

(defparameter *review-fields* '("crm/evidence" "crm/reviewed" "crm/source" "crm/relevance" "crm/next"))
(defparameter *evidence-types* '("lead" "listing" "confirmed" "closed"))

(defun contacts (notes)
  (stable-sort (loop for note in notes when (contact-kind note) collect note)
               #'string-lessp :key #'title))

(defun record-index (notes)
  (let ((table (make-hash-table :test #'equal)))
    (dolist (note notes table)
      (setf (gethash (princ-to-string (id note)) table) note))))

(defun related-records (note notes)
  "Direct inbound relationships only. A person's employer need not be the client."
  (let ((key (princ-to-string (id note))))
    (loop for other in notes
          when (some (lambda (field) (equal key (property other field))) *directory-links*)
            collect other)))

(defun contact-name (note index kind)
  (let* ((key (property note (concatenate 'string "crm/" kind)))
         (record (gethash key index)))
    (cond (record (title record))
          (key (format nil "#~A" key))
          ((equal kind "person") (property note "contact")))))

(defun opportunity-fields (note index)
  (when (opportunity-p note)
    (list (contact-name note index "person") (property note "stage")
          (property note "type") (property note "value") (contact-name note index "organisation")
          (contact-name note index "facility"))))

(defun relationship-field (book kind target)
  (unless (member kind '("person" "organisation" "facility") :test #'equal)
    (error "Choose person, organisation or facility."))
  (when (and target (not (equal kind (contact-kind (find-note book target)))))
    (error "Choose a matching entry from Contacts."))
  (list (concatenate 'string "crm/" kind) (when target (princ-to-string target))))

(defun set-relationship (book note kind target)
  (unless (or (opportunity-p note)
              (and (member (contact-kind note) '("person" "facility" "resource") :test #'equal)
                   (equal kind "organisation")))
    (error "Choose an opportunity, or link a directory entry to an organisation."))
  (update-properties book note (relationship-field book kind target)))

(defun optional-text (field)
  (let ((text (string-trim '(#\Space #\Tab) (single-line field :empty t))))
    (unless (equal text "") text)))

(defun review-entry (book note evidence reviewed source relevance next)
  "Record the review separately from the pipeline stage or an actual appointment."
  (unless (crm-entry-p note) (error "Choose a directory entry or opportunity."))
  (let ((status (optional-text evidence)) (day (valid-date (optional-text reviewed)))
        (origin (optional-text source)))
    (when (and status (not (and (opportunity-p note) (member status *evidence-types* :test #'equal))))
      (error "Use lead, listing, confirmed or closed on an opportunity."))
    (when (and (equal status "confirmed") (not (and day origin)))
      (error "A confirmed opportunity needs a source and review date."))
    (apply #'update-properties book note
           (mapcar #'list *review-fields* (list status day origin (optional-text relevance) (optional-text next))))))

(defun log-contact (book note text)
  (unless (crm-entry-p note) (error "Choose a directory entry or opportunity."))
  (append-text book note (format nil "~A  ~A" (today) (single-line text))))

(defun save-record (book note name fields)
  (single-line name)
  (if note
      (change-note book note
        (lambda (current)
          (append (unless (equal name (title current))
                    (list (d:make-datom (id current) :note/title name)))
                  (property-changes (id current) (properties current) fields))))
      (create-note book name :fields fields)))

(defun save-contact (book note name kind &key (email "") (phone "") (organisation nil supplied))
  (unless (and (member kind '("person" "organisation" "facility" "resource") :test #'equal)
               (or (null note) (equal kind (contact-kind note)))
               (or (null organisation) (not (equal kind "organisation"))))
    (error "Invalid contact type or organisation."))
  (save-record book note name
               (append (list (list "crm/kind" kind)
                             (list "crm/email" (optional-text email))
                             (list "crm/phone" (optional-text phone)))
                       (when supplied (list (relationship-field book "organisation" organisation))))))

(defun save-opportunity (book note name &key (contact "") (stage "") (type "") (value "")
                                         (person nil person-p) (organisation nil organisation-p)
                                         (facility nil facility-p))
  "Keep the original free text separate from any explicit directory selection."
  (when (and note (contact-kind note)) (error "Choose a separate opportunity note."))
  (save-record book note name
               (append (list (list "opportunity" "yes")
                             (list "contact" (optional-text contact))
                             (list "stage" (optional-text stage))
                             (list "type" (optional-text type))
                             (list "value" (optional-text value)))
                       (when person-p (list (relationship-field book "person" person)))
                       (when facility-p (list (relationship-field book "facility" facility)))
                       (when organisation-p (list (relationship-field book "organisation" organisation))))))

(defun add-follow-up (book parent action day &key (time "") (lead ""))
  "Keep each commitment on its own schedule, with a live reference to the original."
  (day-time day)
  (let ((key (id (find-note book (id parent)))))
    (multiple-value-bind (spec extras)
        (schedule-fields nil nil day time "" "" lead "" "" "mint")
      (multiple-value-bind (date fields) (parse-plan spec)
        (create-note book action :text (format nil "[[hypo:~D]]" key) :scheduled date
                     :fields (list* (list "follow-up" (princ-to-string key)) (append fields extras)))))))

(defun follow-up-day (note)
  "Earliest outstanding occurrence. A subsequent calendar edit can add recurrence."
  (when (property note "follow-up") (first-open-day note)))

(defun follow-ups (notes)
  ;; Compute the date once per action rather than during comparisons.
  (mapcar #'cdr
          (stable-sort
           (loop for note in notes for day = (follow-up-day note)
                 when day collect (cons (concatenate 'string day (event-time note day)) note))
           #'string< :key #'car)))

(defun pipeline (notes &optional (actions (follow-ups notes)))
  "Opportunities in next-action order, then those without an open action."
  (let ((by-id (make-hash-table :test #'equal)) ordered)
    (dolist (note notes)
      (when (opportunity-p note) (setf (gethash (princ-to-string (id note)) by-id) note)))
    (loop for action in actions for key = (property action "follow-up")
          for note = (gethash key by-id)
          when note do (push note ordered) (remhash key by-id))
    (nconc (nreverse ordered)
           (loop for note in notes when (gethash (princ-to-string (id note)) by-id) collect note))))

(defun next-action (note actions)
  (find (princ-to-string (id note)) actions :key (lambda (n) (property n "follow-up")) :test #'equal))

(defun follow-up-parent (note notes)
  (let ((key (property note "follow-up")))
    (when key (find (parse-integer key) notes :key #'id))))

(defun matches-crm (note query index)
  (when (crm-entry-p note)
    (flet ((matches (s) (and s (search query s :test #'char-equal))))
      (or (some (lambda (key) (matches (property note key))) *review-fields*)
          (if (opportunity-p note)
              (some #'matches (opportunity-fields note index))
              (or (matches (property note "crm/email")) (matches (property note "crm/phone"))
                  (matches (contact-kind note)) (matches (contact-name note index "organisation"))))))))

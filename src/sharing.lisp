(in-package #:hypomnema)

;; Portal entries are not editable documents or records. Their IDs are the
;; notebook transactions that created them. No link credentials are stored.
(define-condition portal-denied (error) ()
  (:report "This portal or release is not available."))

(defun portal-events (view)
  (sort (loop for ref in (tx:view-lookup-value view :note/kind "portal")
              for entry = (tx:view-pull view (d:datom-e ref))
              collect (yason:parse (getf entry :line/text)))
        #'< :key (lambda (row) (gethash "id" row))))

(defun record-portal-event (writer view action guest &rest fields)
  (let* ((basis (1+ (tx:basis-tx-id view)))
         (event (apply #'report-fields "id" basis "guest" (or guest basis)
                       "action" action "day" (today) fields)))
    (unless (gethash "actor" event) (setf (gethash "actor" event) "owner"))
    (tx:transact writer
      (list (d:make-datom :entry :note/kind "portal")
            (d:make-datom :entry :line/text (json event))))
    event))

(defun through-date (day &optional limit)
  (unless (and (valid-date day) (string>= day (today)) (or (not limit) (string<= day limit)))
    (error "Choose today or a later date within the guest's access period."))
  day)

(defun guest-identity (view person organisation)
  (let ((p (materialize view person)) (org (materialize view organisation)))
    (unless (and (equal (contact-kind p) "person") (equal (contact-kind org) "organisation")
                 (equal (property p "crm/organisation") (princ-to-string organisation)))
      (error 'portal-denied))
    (values (title p) (title org))))

(defun portal-grant (book person organisation role through &key person-revision organisation-revision)
  (unless (member role '("reader" "reviewer") :test #'equal) (error "Choose reader or reviewer."))
  (with-store (writer view book)
    (when (or (and person-revision (/= person-revision (revision (materialize view person))))
              (and organisation-revision (/= organisation-revision (revision (materialize view organisation)))))
      (error 'stale-edit))
    (multiple-value-bind (name company) (guest-identity view person organisation)
      (record-portal-event writer view "grant" nil "person" person "organisation" organisation
                           "identity" (ironclad:byte-array-to-hex-string (ironclad:random-data 16))
                           "name" name "company" company "role" role "through" (through-date through)))))

(defun guest-status (view guest day)
  (cond ((gethash "revoked" guest) "revoked")
        ((string< (gethash "through" guest) day) "expired")
        ((handler-case
             (multiple-value-bind (name company)
                 (guest-identity view (gethash "person" guest) (gethash "organisation" guest))
               (and (equal name (gethash "name" guest)) (equal company (gethash "company" guest))))
           (portal-denied () nil)) "active")
        (t "suspended")))

(defun sharing-index (view &optional (day (today)))
  "Fold the access ledger from this snapshot only. No fallback to an older release."
  (let ((guests (make-hash-table)) (releases (make-hash-table)) (events (portal-events view)))
    (dolist (event events)
      (let* ((id (gethash "id" event)) (action (gethash "action" event))
             (guest (gethash (gethash "guest" event) guests))
             (release (gethash (gethash "release" event) releases)))
        (cond ((equal action "grant") (setf (gethash id guests) (alexandria:copy-hash-table event)))
              ((equal action "revoke") (setf (gethash "revoked" guest) id))
              ((equal action "share")
               (let ((row (alexandria:copy-hash-table event)))
                 (setf (gethash id releases) row)
                 (push row (gethash "releases" guest))))
              ((equal action "withdraw") (setf (gethash "withdrawn" release) id))
              ((equal action "review") (setf (gethash "review" release) event))
              (t (error 'portal-denied)))))
    (loop for guest being the hash-values of guests
          for status = (guest-status view guest day) do
      (setf (gethash "status" guest) status)
      (dolist (row (gethash "releases" guest))
        (setf (gethash "status" row)
              (cond ((gethash "withdrawn" row) "withdrawn")
                    ((string< (gethash "through" row) day) "expired")
                    (t status))))
      (setf (gethash "releases" guest) (coerce (gethash "releases" guest) 'vector)))
    (values guests releases events)))

(defun check-trash-links (view note)
  (let ((key (id note)))
    (when (or (crm-entry-p note) (topic-p note) (property note "request/state")
              (property note "event/archived"))
      (error "Choose a regular note, not a directory entry, topic, request or archived event."))
    (when (or (loop for record in (snapshot-items view t)
                    thereis (property record (format nil "link/document/~D" key)))
              (loop for other in (snapshot-items view nil)
                    thereis (equal (property other "follow-up") (princ-to-string key))))
      (error "Unlink the record or follow-up first."))
    (when (loop for entry being the hash-values of (nth-value 1 (sharing-index view))
                thereis (and (eql key (gethash "note" entry))
                             (member (gethash "status" entry) '("active" "suspended") :test #'equal)))
      (error "Withdraw guest releases before moving this note to Trash."))))

;; Change only the indexed kind and revision chain. Children and attachments
;; retain their IDs; ordinary reads and writes cannot target trashed notes.
(defun change-trash-state (book key expected restore-p)
  (with-store (writer view book)
    (unless (equal (getf (tx:view-pull view key) :note/kind) (if restore-p "trash" "document"))
      (error 'stale-edit))
    (let ((note (materialize view key nil t)))
      (unless (eql expected (revision note)) (error 'stale-edit))
      (unless restore-p (check-trash-links view note))
      (let* ((journal (property note "journal"))
             (replacement (and restore-p journal
                               (find journal (snapshot-items view nil) :test #'equal
                                     :key (lambda (n) (property n "journal"))))))
        (materialize
          (tx:transact writer
            (list* (d:make-datom key :note/kind (if restore-p "document" "trash"))
                   (d:make-datom key :note/previous expected)
                   (d:make-datom key :note/revision (1+ (tx:basis-tx-id view)))
                   ;; Keep a newly created daily page as the canonical journal.
                   (when replacement (property-changes key (properties note) '(("journal" nil))))))
          key nil t)))))

(defun move-to-trash (book key expected)
  (change-trash-state book key expected nil))

(defun restore-from-trash (book key expected)
  (change-trash-state book key expected t))

(defun portal-register (book)
  "Owner's register, including closed releases and feedback."
  (with-store (writer view book)
    (multiple-value-bind (guests releases events) (sharing-index view)
      (declare (ignore releases))
      (report-fields "guests" (coerce (loop for e in events when (equal (gethash "action" e) "grant")
                                             collect (gethash (gethash "id" e) guests)) 'vector)
                     "events" (coerce events 'vector)))))

(defun active-entry (row)
  (unless (and row (equal "active" (gethash "status" row))) (error 'portal-denied))
  row)

(defun portal-share (book guest key expected through)
  (with-store (writer view book)
    (let* ((who (active-entry (gethash guest (sharing-index view))))
           (note (materialize view key)))
      (unless (eql expected (revision note)) (error 'stale-edit))
      (when (some (lambda (r) (and (eql key (gethash "note" r)) (equal "active" (gethash "status" r))))
                  (gethash "releases" who))
        (error "Withdraw the current release for this guest first."))
      (record-portal-event writer view "share" guest "note" key "revision" expected "title" (title note)
                           "through" (through-date through (gethash "through" who))))))

(defun portal-revoke (book guest)
  (with-store (writer view book)
    (let ((who (gethash guest (sharing-index view))))
      (unless (and who (not (gethash "revoked" who))) (error 'portal-denied))
      (record-portal-event writer view "revoke" guest))))

(defun portal-withdraw (book release)
  (with-store (writer view book)
    (let ((row (gethash release (nth-value 1 (sharing-index view)))))
      (unless (and row (not (gethash "withdrawn" row))) (error 'portal-denied))
      (record-portal-event writer view "withdraw" (gethash "guest" row) "release" release))))

(defun guest-release (view row)
  ;; Build a fresh allowlist. In particular do not pass the owner's detail,
  ;; link resolver, attachment list or any other workspace data to a guest.
  (let* ((basis (gethash "revision" row)) (note (materialize (at-basis view basis) (gethash "note" row)))
         (review (gethash "review" row)))
    (unless (= basis (revision note)) (error 'portal-denied))
    (report-fields "release" (gethash "id" row) "title" (title note) "source" (source note)
                   "revision" basis "through" (gethash "through" row)
                   "review" (when review
                              (report-fields "day" (gethash "day" review) "decision" (gethash "decision" review)
                                             "comment" (gethash "comment" review))))))

(defun portal-principal (guests guest identity)
  ;; A replacement notebook can reuse a transaction number, not this grant ID.
  (let ((who (active-entry (gethash guest guests))))
    (when (and identity (not (equal identity (gethash "identity" who)))) (error 'portal-denied))
    who))

(defun portal-view (book guest &optional identity)
  (with-store (writer view book)
    (let ((who (portal-principal (sharing-index view) guest identity)))
      (values (report-fields "name" (gethash "name" who) "company" (gethash "company" who)
                             "role" (gethash "role" who) "through" (gethash "through" who)
                             "releases" (coerce (loop for row across (gethash "releases" who)
                                                      when (equal "active" (gethash "status" row))
                                                        collect (guest-release view row)) 'vector))
              (gethash "identity" who)))))

(defun portal-review (book guest release decision comment &optional identity)
  "The server supplies GUEST. Only one attributed response per release."
  (with-store (writer view book)
    (multiple-value-bind (guests releases) (sharing-index view)
      (let ((who (portal-principal guests guest identity)) (row (active-entry (gethash release releases))))
        (unless (and (eql guest (gethash "guest" row)) (equal "reviewer" (gethash "role" who))
                     (not (gethash "review" row)) (member decision '("accept" "changes") :test #'equal))
          (error 'portal-denied))
        (check-type comment string)
        (when (or (equal decision "changes") (plusp (length comment))) (reference-text comment 1000))
        (record-portal-event writer view "review" guest "release" release
                             "actor" (gethash "person" who) "decision" decision "comment" comment)))))

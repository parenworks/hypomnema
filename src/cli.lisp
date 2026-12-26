(defpackage #:hypomnema.cli
  (:use #:cl #:hypomnema)
  (:import-from #:hypomnema.tui #:safe-text)
  (:export #:main))

(in-package #:hypomnema.cli)

(defparameter *usage*
  "Hypomnema  /  A personal notebook
  hypo desktop                   Open the native Qt Quick workspace
  hypo desktop --dashboard       Open the management dashboard
  hypo dashboard | dashboard-json   Operational review for this notebook
  hypo web                       Start private loopback web workspace
  hypo web --tailnet             Owner workspace behind Tailscale Serve
  hypo modules | module-info NAME | module-history [NAME]
  hypo module-check NAME | module-enable NAME | module-disable NAME
  hypo module-check NAME upgrade | module-upgrade NAME
  hypo module-pin NAME | module-hide NAME | module-remove NAME
  hypo module-preview FILE | module-install FILE     Review or apply a JSON definition
  hypo home | module-report NAME [BASIS] | module-json [NAME [BASIS]]
  hypo module-review NAME [BASIS]  Show the specialist review queue
  hypo module-draft NAME [BASIS]   Save an Org report as a private note
  hypo module-move ID REV STAGE    Move one workflow step
  hypo module-git ID REV PATH [ID REV PATH ...]  Observe local checkouts together, never fetch
  hypo module-csl [BIBLIOGRAPHY [BASIS]]  Export publications or a reading list as CSL JSON
  hypo research|research-json [BASIS]    Review evidence, references and manuscripts
  hypo refs-import csl|bib FILE [TOKEN]  Preview first, then repeat with the review token
  hypo refs-export csl|bib [all|BIBLIOGRAPHY|MANUSCRIPT [BASIS]]
  hypo manuscript|manuscript-draft ID [BASIS]   Read Org or save a private draft
  hypo manuscript-pdf ID NEW.pdf [BASIS]        Render a reading copy with Typst
  hypo consult-quote CARD REV CLIENT UNITS TITLE   Create a proposal at a captured rate
  hypo consult-start PROPOSAL REV [PROJECT]        Plan an accepted engagement
  hypo consult-document ID [BASIS] | consult-draft ID [BASIS]   Preview Org or save a private draft
  hypo consult-pdf ID NEW.pdf [BASIS]   Export a client draft with local Typst
  hypo consult-number ID REV [FIRST]    Reserve a reference, e.g. INV-0001
  hypo consult-items ID REV FILE|-       Replace charges from JSON
  hypo consult-edition ID REV review|approve|issue|withdraw|supersede
  hypo consult-history ID               Show retained editions and their checksums
  hypo consult-copy ID NEW.pdf [BASIS]  Extract the exact retained PDF
  hypo consult-mail ID REV TO NEW.eml   Prepare an unsent email with the issued PDF
  hypo portal-grant PERSON ORG reader|reviewer THROUGH
  hypo portal-preview NOTE        Check the exact text and revision before sharing
  hypo portal-share GUEST NOTE REVISION THROUGH
  hypo portal-list | portal-log [GUEST]
  hypo portal-withdraw RELEASE | portal-revoke GUEST
  hypo portal GUEST               Temporary local guest view. Dates use YYYY-MM-DD.

  hypo                           Open the terminal notebook
  hypo capture TEXT              Save a quick thought
  hypo note TITLE [TEXT|-]       New note; - reads source from stdin
  hypo list | search WORDS       Recent notes or full-text matches
  hypo search-json               Read a query on stdin, return matching titles and IDs
  hypo duplicate ID REV TITLE    Copy text, tags, collection, topics and attachments
  hypo detach ID REV NAME        Remove an attachment from the current revision
  hypo trash [ID REV]            List Trash or move a note to Trash
  hypo untrash ID REV            Restore a note from Trash
  hypo show ID [BASIS]           Read numbered source lines
  hypo export ID [BASIS]         Write an Org document to stdout
  hypo outline ID                List headings
  hypo append ID TEXT|-          Append source
  hypo check ID ITEM             Add a checkbox
  hypo task ID LINE DATE|-       Schedule one checkbox or clear its date
  hypo toggle ID LINE            Check or uncheck a numbered line
  hypo edit ID LINE TEXT         Replace one line
  hypo rename ID TITLE           Rename without breaking links
  hypo link ID TARGET            Add an Org link to another note
  hypo link ID URL [LABEL]       Append an HTTP(S) reference
  hypo links ID                  List numbered web links
  hypo open-link ID NUMBER       Open a web link in your browser
  hypo backlinks ID              Find notes linking here
  hypo topic NAME                Create or reopen a topic page
  hypo topics [TOPIC]            List pages or a topic's documents
  hypo join ID TOPIC             Link a document to a topic ID
  hypo leave ID TOPIC            Remove membership, keeping the document
  hypo journal [DATE]            Open or create a daily entry
  hypo dev-catalog               List project and ADR IDs from mnemo references-json on stdin
  hypo dev-resume REPOSITORY [register]   Handover, optionally check references-json on stdin
  hypo dev-pause SESSION REV NEXT    Pause with observed dependency versions and the next action
  hypo dev-scan ID REV PATH [ID REV PATH ...]    Observe Git and committed root ASDF definitions
  hypo dev-plan [BASIS] | dev-impact ID [BASIS]    Build order and reverse dependencies
  hypo dev-system NAME [BASIS]    Trace one ASDF system without unrelated siblings
  hypo dev-changes FROM_BASIS [TO_BASIS]   Compare observed inputs and run results
  hypo dev-centre [BASIS] | dev-runs ID [BASIS]     Action queue or run history
  hypo dev-run ID REV PATH build|test [DEP_ID PATH ...] [--artifact OUTPUT] -- PROGRAM [ARG ...]
  hypo dev-check ID REV installed|deployed PATH | dev-check ID REV running PID
  hypo dev-link ID PROJECT [ADR_ID]  Select one link from the same input
  hypo dev-sextant ID PATH LINE COLUMN   Record a one-based source location
  hypo dev-caline ID [REVIEW]    Review one copied channel line on stdin, then confirm
  hypo dev-links ID [BASIS] | dev-unlink ID LINK_ID
  hypo record-types | records [TYPE] | record ID [BASIS]
  hypo record-new TYPE TITLE [FIELD=VALUE ...]
  hypo record-name ID TITLE | record-set ID FIELD VALUE | record-clear ID FIELD
  hypo record-link ID ROLE TARGET | record-unlink ID ROLE TARGET
  hypo record-notes ID | note-records NOTE_ID
  hypo record-history ID | record-restore ID BASIS
  hypo record-views | record-view NAME
  hypo work-add PROJECT_ID CATEGORY TITLE [YYYY-MM-DD]
  hypo forecast|forecast-json [all|SCOPE [AT [BASELINE]]]   Plan dates, capacity and costs
  hypo forecast-save all|SCOPE NAME    Capture a private baseline note
  hypo capacity|capacity-json [all|SCOPE [START [DAYS [AT]]]]   Check the team and outside work
  hypo portfolio|portfolio-json [all|SCOPE [START DAYS [PERSON WEEKDAYS MINUTES 'RATE CCY']]]
  hypo level-apply BASIS TASK TARGET all|SCOPE START DAYS [PERSON WEEKDAYS MINUTES 'RATE CCY']
  hypo finance|finance-json [all|SCENARIO [AT [DELAY [BILL_MONTHS [HORIZON]]]]]
  hypo finance-actuals SCENARIO BASIS   Compare a past forecast with present transactions
  hypo work [list|board|schedule] [PROJECT_PROGRAMME_OR_PORTFOLIO_ID]
  hypo commands                  List explicitly loaded Lisp commands
  hypo views | view NAME         List or open a trusted sidebar view
  hypo run COMMAND [ID]          Run a Lisp command with an optional note
  hypo migrate KIND DIR [REVIEW] Preview obsidian or notion, or apply to an empty book
  hypo collection ID PATH        Set nested notebook e.g. Work/Lisp
  hypo tags ID TAGS              Set space-separated tags e.g. dev/lisp
  hypo pin|favorite|template ID   Toggle a flag
  hypo from ID TITLE             Make a copy expanding {{date}}
  hypo orphans                   Notes with no incoming references
  hypo save-search NAME QUERY    Save a search or #tag or @path
  hypo saved NAME                Run a saved search
  hypo schedule ID DATE [HH:MM] [weekly] [until=DATE] [!YYYY-MM-DD] [~MINUTES]
  hypo skip ID ORIGINAL_DATE | reset-date ID ORIGINAL_DATE
  hypo reschedule ID ORIGINAL_DATE NEW_DATE [HH:MM]
  hypo week|month [DATE]         Calendar and scheduled occurrences
  hypo done ID [DATE]            Complete or reopen just this occurrence
  hypo ics                        Write iCalendar to stdout
  hypo import-ics FILE [apply]    Preview first; apply skips known UIDs
  hypo caldav URL [apply]         Read-only HTTPS calendar import
  hypo reminders [notify]         Preview or send due desktop alerts
  hypo snooze ID DATE MINUTES | ack ID DATE
  hypo agenda | today            Scheduled notes or personal day plan
  hypo today-json                Day plan rows only, without the notebook workspace
  hypo archive-event ID REV      Retire an empty standalone event, keeping history
  hypo archived-events           Show archived events and the revision to restore
  hypo opportunity NAME [CONTACT] [STAGE] [TYPE] [VALUE]
  hypo contact NAME [EMAIL] [PHONE] [ORG_ID]
  hypo organisation NAME [EMAIL] [PHONE]
  hypo facility NAME [EMAIL] [PHONE] [ORG_ID]
  hypo resource NAME [EMAIL] [PHONE] [ORG_ID]
  hypo contacts                  List directory entries with their IDs
  hypo relate ID person|organisation|facility TARGET_ID|-
  hypo crm ID | crm-project PROJECT_OR_PROGRAMME_ID
  hypo crm-review ID EVIDENCE DATE SOURCE RELEVANCE NEXT   Use empty strings to clear
  hypo log-contact ID TEXT       Record correspondence without sending it
  hypo correspondence list [PROJECT]
  hypo correspondence import FILE.eml|- [--project ID] [--contact ID] [--organisation ID]
       [--kind correspondence|note|project|task] [--direction incoming|outgoing]
       [--follow-up YYYY-MM-DD] [--confirm TOKEN]   Preview first, then repeat to import
  hypo request-new PROJECT FROM SUBJECT [CATEGORY [DUE [STEPS [CONTACT]]]]  Read text on stdin
  hypo request-mail PROJECT [CATEGORY [DUE [STEPS [CONTACT]]]]  Read plain mail on stdin
  hypo requests [all] | request ID [BASIS]
  hypo request-approve ID REVISION [COMMENT] | request-decline ID REVISION REASON
  hypo request-revise ID REVISION SUBJECT CATEGORY [DUE]
  hypo report|report-json [all|SCOPE [AT [COMPARE]]]  Use now, YYYY-MM-DD or bN
  hypo report-library             Presets, saved definitions and edition events as JSON
  hypo report-save SPEC           Save a reusable definition in this notebook
  hypo report-preview SPEC [BOOK ...]  JSON preview with review token
  hypo report-org SPEC [BOOK ...]      Human-readable Org preview
  hypo report-export SPEC TOKEN NEW.org|NEW.pdf [BOOK ...]
  hypo report-review SPEC TOKEN [BOOK ...]   Retain exact Org and PDF for approval
  hypo report-history [EDITION]   Edition history as JSON
  hypo report-edition EDITION REV approve|withdraw|issue|supersede
  hypo report-edition EDITION REV distribute RECIPIENT   Log manual distribution only
  hypo report-copy EDITION REV NEW.pdf|NEW.org|NEW.json
  hypo report-mail EDITION REV TO NEW.eml    Prepare unsent email for issued edition
  SPEC: preset, saved:N, JSON file or - for stdin. BOOK: managed folder or Personal.
  hypo follow-up ID ACTION DATE [HH:MM] [MINUTES]
  hypo pipeline | follow-ups     Opportunities or outstanding actions, earliest first
  hypo history ID                See previous revisions
  hypo recover ID                Save a stranded draft as a new note
  hypo restore ID BASIS          Restore an old revision as a new change
  hypo attach ID FILE            Store an attachment up to 4 MiB
  hypo attachments ID            List attachment names
  hypo extract ID NAME NEWFILE   Extract without overwriting
  hypo detach ID NAME            Remove from current revision only
  hypo export-all NEWDIR         Plain Org, JSON and binary attachments
  hypo keygen NEWFILE            Create a private key, never print it
  hypo backup [DIR]              Encrypted local backup; optional HYPO_NAS
  hypo verify ARCHIVE            Verify a complete archive in memory
  hypo restore-copy ARCHIVE DIR  Restore into a new encrypted directory
  hypo copy-without ID NEWDIR    Fresh current state excluding one note

Use HYPO_DB=/absolute/path/book.log for a separate notebook.
HYPO_KEY_FILE opens an encrypted book. HYPO_BACKUP_KEY_FILE selects an archive key.")

(defun number-arg (arg)
  (let ((text (string-left-trim '(#\# #\b) arg)))
    (unless (and (plusp (length text)) (every #'digit-char-p text) (plusp (parse-integer text)))
      (error "Expected a positive number."))
    (parse-integer text)))

(defun input (text)
  (if (equal text "-") (uiop:slurp-stream-string *standard-input*) text))

(defun input-file (name)
  (if (equal name "-") (input "-") (uiop:read-file-string name :external-format :utf-8)))

(defun caldav-data (url)
  (unless (uiop:string-prefix-p "https://" url) (error "CalDAV requires HTTPS."))
  (let* ((query "<c:calendar-query xmlns:d='DAV:' xmlns:c='urn:ietf:params:xml:ns:caldav'>
<d:prop><c:calendar-data/></d:prop>
<c:filter><c:comp-filter name='VCALENDAR'><c:comp-filter name='VEVENT'/>
</c:comp-filter></c:filter></c:calendar-query>")
         (xml (uiop:run-program
               (list "curl" "-q" "-fsS" "--max-time" "30" "--netrc-optional" "-X" "REPORT"
                     "-H" "Depth: 1" "-H" "Content-Type: application/xml" "--data-binary" query "--" url)
               :output :string)))
    (with-output-to-string (out)
      (plump:traverse (plump:parse xml)
                      (lambda (node)
                        (when (and (plump:element-p node)
                                   (string-equal "calendar-data"
                                                 (car (last (uiop:split-string (plump:tag-name node)
                                                                               :separator '(#\:))))))
                          (write-line (plump:text node) out)))))))

(defun display-row (note)
  (multiple-value-bind (done total) (progress note)
    (format t "#~D  b~D  ~@[~A  ~]~A~A~%" (id note) (revision note)
            (and (scheduled note) (plan-text note)) (safe-text (title note))
            (if (plusp total) (format nil "  [~D/~D]" done total) ""))))

(defun display-list (notes)
  (if notes (mapc #'display-row notes) (write-line "No matching notes.")))

(defun display-contacts (notes)
  (let ((index (hypomnema::record-index notes)))
    (dolist (note (contacts notes))
      (format t "#~D  ~A  ~A~{  /  ~A~}~%" (id note) (safe-text (contact-kind note)) (safe-text (title note))
              (mapcar #'safe-text
                      (remove nil (list (hypomnema::contact-name note index "organisation")
                                        (property note "crm/email") (property note "crm/phone"))))))))

(defun display-pipeline (notes actions-only)
  (let* ((actions (follow-ups notes))
         (index (hypomnema::record-index notes))
         (rows (if actions-only actions (pipeline notes actions)))
         (day (today)))
    (unless rows (write-line "No matching notes."))
    (dolist (note rows)
      (let* ((action (if actions-only note (hypomnema::next-action note actions)))
             (parent (if actions-only (hypomnema::follow-up-parent note notes) note))
             (date (when action (follow-up-day action))))
        (when parent
          (format t "#~D  ~A~{  /  ~A~}~%" (id parent) (safe-text (title parent))
                  (mapcar #'safe-text (remove nil (hypomnema::opportunity-fields parent index)))))
        (if action
            (format t "  #~D  ~A~@[ ~A~]  ~A  ~A~%" (id action) date (hypomnema::event-time action date)
                    (cond ((string< date day) "Overdue") ((equal date day) "Today") (t "Upcoming"))
                    (safe-text (title action)))
            (write-line "  No open follow-up"))))))

(defun display-crm (book key project-p)
  (multiple-value-bind (notes rows) (library-snapshot book)
    (let* ((index (hypomnema::record-index notes)) (actions (follow-ups notes))
           (entries (if project-p (project-directory key rows notes)
                        (list (or (find key notes :key #'id) (error "Unknown entry."))))))
      (dolist (note entries)
        (unless (crm-entry-p note) (error "Choose a directory entry or opportunity."))
        (format t "#~D  ~A  ~A~%" (id note) (or (contact-kind note) "opportunity") (safe-text (title note)))
        (flet ((field (label value)
                 (when value (format t "  ~A: ~A~%" label (safe-text value)))))
          (dolist (name hypomnema::*directory-links*)
            (let ((target (gethash (property note name) index)))
              (when target (field (subseq name 4) (work-label target)))))
          (dolist (name '("crm/email" "crm/phone" "stage" "type" "value"))
            (field name (property note name)))
          (unless (property note "crm/person") (field "contact" (property note "contact")))
          (dolist (name hypomnema::*review-fields*) (field (subseq name 4) (property note name)))
          (unless project-p
            (dolist (p (crm-projects note rows)) (field (record-kind p) (work-label p)))
            (dolist (other (related-records note notes)) (field "Linked" (work-label other))))
          (dolist (action actions)
            (when (equal (property action "follow-up") (princ-to-string (id note)))
              (field (follow-up-day action) (work-label action)))))))))

(defun display-source (note &key outline)
  (display-row note)
  (loop for block in (blocks note) for i from 1
        when (or (not outline) (typep block 'heading))
          do (format t "~4D  ~A~%" i
                     (if (and (interactive-stream-p *standard-output*) (not (uiop:getenv "NO_COLOR")))
                         (hypomnema.tui:linked-source block)
                         (safe-text (source block))))))

(defun export-org (note)
  (format t "#+title: ~A~%#+hypo_id: ~D~%" (title note) (id note))
  (when (scheduled note) (format t "#+hypo_scheduled: ~A~%" (scheduled note)))
  (write-string (if (interactive-stream-p *standard-output*)
                    (format nil "~{~A~^~%~}" (mapcar (lambda (b) (safe-text (source b))) (blocks note)))
                    (source note))))

(defun notify-reminder (text)
  (let ((body (safe-text text)))
    (unless (ignore-errors
              (zerop (nth-value 2 (uiop:run-program (list "notify-send" "--" "Hypomnema" body)
                                                    :ignore-error-status t))))
      ;; Some Wayland sessions have no org.freedesktop.Notifications owner.
      ;; Zenity returns 5 when a displayed dialog expires without a click.
      (unless (member (ignore-errors
                        (nth-value 2 (uiop:run-program
                                      (list "zenity" "--info" "--no-markup" "--timeout=30"
                                            "--title=Hypomnema reminder" "--text" body)
                                      :ignore-error-status t)))
                      '(0 5))
        (error "Could not display reminder. It will be retried.")))))

(defun display-record (record &optional detail)
  (format t "#~D  b~D  ~A  ~A~%" (id record) (revision record)
          (safe-text (record-kind record)) (safe-text (title record)))
  (when detail
    (loop for (name kind text) in (hypomnema::record-fields record) do
      (format t "  ~A (~A): ~A~%" (safe-text name) (safe-text kind) (safe-text text)))
    (loop for (role key) in (record-links record) do
      (format t "  ~A -> #~D~%" (safe-text role) key))))

(defun display-work (items mode)
  (format t "~D of ~D done~%" (count "done" items :test #'equal :key (lambda (i) (getf i :lane)))
          (length items))
  (dolist (group (work-groups items mode))
    (format t "~%~A (~D)~%" (car group) (length (cdr group)))
    (dolist (item (cdr group))
      (format t "  ~A  ~A  ~A  ~A~:[~; overdue~]~%"
              (getf item :lane) (getf item :category) (safe-text (work-label (getf item :row)))
              (or (getf item :due) "Undated") (getf item :overdue))
      (dolist (key '(:projects :assignees :blocked))
        (when (getf item key)
          (format t "    ~(~A~): ~{~A~^, ~}~%" key
                  (mapcar (lambda (r) (safe-text (work-label r))) (getf item key))))))))

(defun record-command (book args)
  (destructuring-bind (op &optional a b c &rest more) args
    (declare (ignore more))
    (hypomnema.extensions:load-extensions)
    (flet ((cmd (name count &optional (max count))
             (and (equal op name) (<= count (1- (length args)) max)))
           (row () (find-record book (number-arg a))))
      (cond
        ((cmd "work" 0 2)
         (display-work (work-plan (records book) (and b (number-arg b))) (or a "list")))
        ((cmd "work-add" 3 4)
         (display-record (add-work book (number-arg a) b c (fifth args)) t))
        ((cmd "record-types" 0)
         (dolist (schema (append (hypomnema.extensions:record-types) (module-schemas (module-history book))))
           (write-line (hypomnema.extensions:identifier schema))
           (loop for (name type target) in (hypomnema.extensions:schema-fields schema) do
             (format t "  ~A: ~A~@[ -> ~A~]~%" name (string-downcase type) target))))
        ((cmd "record-views" 0)
         (dolist (v (hypomnema.extensions:record-views))
           (format t "~A  ~A~%" (safe-text (hypomnema.extensions:identifier v))
                   (safe-text (hypomnema.extensions:label v)))))
        ((cmd "record-view" 1)
         (mapc #'display-record
               (hypomnema.extensions:invoke (hypomnema.extensions:find-record-view a) (records book))))
        ((cmd "records" 0 1)
         (dolist (row (records book))
           (when (or (null a) (equal a (record-kind row))) (display-record row))))
        ((cmd "record" 1 2)
         (display-record (find-record book (number-arg a) :basis (and b (number-arg b))) t))
        ((cmd "record-history" 1)
         (dolist (row (record-history book (number-arg a))) (display-record row t)))
        ((or (cmd "record-notes" 1) (cmd "note-records" 1))
         (multiple-value-bind (notes rows) (library-snapshot book)
           (let ((key (number-arg a)))
             (if (equal op "record-notes")
                 (display-list (record-documents (or (find key rows :key #'id) (error "Unknown record.")) notes))
                 (dolist (row rows)
                   (when (find key (record-links row "document") :key #'second) (display-record row)))))))
        (t
         (display-record
          (cond
            ((cmd "record-new" 2 most-positive-fixnum)
             (create-record book a b
               (loop for pair in (cdddr args) for pos = (or (position #\= pair) (error "Use FIELD=VALUE."))
                     collect (list (subseq pair 0 pos) (subseq pair (1+ pos))))))
            ((cmd "record-name" 2) (rename-record book (row) b))
            ((or (cmd "record-set" 3) (cmd "record-clear" 2)) (set-record-value book (row) b c))
            ((or (cmd "record-link" 3) (cmd "record-unlink" 3))
             (set-record-link book (row) b (number-arg c) (equal op "record-link")))
            ((cmd "record-restore" 2) (restore-record book (row) (number-arg b)))
            (t (error "Check the record command and arguments with hypo help."))) t))))))

(defun display-request (note &optional detail)
  (flet ((field (key) (safe-text (or (property note key) ""))))
    (unless (property note "request/state") (error "Not a request."))
    (format t "#~D  b~D  ~A  ~A  ~A~%" (id note) (revision note)
            (or (request-stage note) (field "request/state"))
            (field "request/subject") (field "request/from"))
    (when detail
      (format t "Project #~A  ~A  ~A~@[  Contact #~A~]~%Steps: ~A~%"
              (field "request/project") (field "request/category") (field "request/due")
              (property note "request/contact") (field "request/route"))
      (dolist (key '("request/log" "request/message"))
        (dolist (line (hypomnema::lines (property note key)))
          (format t "  ~A~%" (safe-text line)))))))

(defun read-plain-mail (message)
  (let ((headers (make-hash-table :test #'equalp)))
    (loop for raw in (hypomnema::lines message)
          for line = (string-right-trim '(#\Return) raw)
          for colon = (position #\: line)
          until (equal line "")
          do (unless colon (error "Use simple, unfolded mail headers or request-new."))
             (let ((name (subseq line 0 colon)))
               (when (member name '("From" "Subject" "Content-Type" "Content-Transfer-Encoding") :test #'string-equal)
                 (when (gethash name headers) (error "Duplicate mail header."))
                 (setf (gethash name headers) (string-trim '(#\Space #\Tab) (subseq line (1+ colon))))))
          finally (unless (and line (gethash "From" headers) (gethash "Subject" headers)
                               (cl-ppcre:scan "(?i)^text/plain(?:;|$)" (gethash "Content-Type" headers "text/plain"))
                               (member (gethash "Content-Transfer-Encoding" headers "8bit")
                                       '("7bit" "8bit") :test #'string-equal))
                    (error "Supply plain mail with From and Subject or use request-new.")))
    (values (gethash "From" headers) (gethash "Subject" headers))))

(defun request-command (book args)
  (destructuring-bind (op &rest params) args
    (cond ((equal op "requests")
           (unless (or (null params) (equal params '("all"))) (error "Use requests [all]."))
           (mapc #'display-request (requests (documents book) (null params))))
          ((equal op "request")
           (destructuring-bind (key &optional basis) params
             (multiple-value-bind (notes rows) (library-snapshot book :basis (and basis (number-arg basis)))
               (let ((note (or (find (number-arg key) notes :key #'id) (error "No such request."))))
                 (display-request note t)
                 (let ((work (request-work note rows))) (when work (display-record work)))))))
          ((member op '("request-new" "request-mail") :test #'equal)
           (let* ((project (number-arg (pop params)))
                  (buffer (make-string 100001))
                  (message (subseq buffer 0 (read-sequence buffer *standard-input*))))
             (multiple-value-bind (sender subject)
                 (if (equal op "request-mail") (read-plain-mail message) (values (pop params) (pop params)))
               (destructuring-bind (&optional (category "task") (due "") (steps "Review") contact) params
                 (display-request (propose-request book project subject sender message
                                   :category category :due due :route steps :contact (and contact (number-arg contact))))))))
          (t
           (destructuring-bind (key revision &rest fields) params
             (multiple-value-bind (note work)
                 (apply #'review-request book (number-arg key) (number-arg revision) (subseq op 8)
                        (if (equal op "request-revise")
                            (destructuring-bind (subject category &optional (due "")) fields
                              (list :subject subject :category category :due due))
                            (destructuring-bind (&optional (reason "")) fields (list :reason reason))))
               (display-request note)
               (when work (display-record work t))))))))

(defun portal-list (book)
  (loop for g across (gethash "guests" (portal-register book)) do
    (format t "Guest ~D  ~A #~D / ~A #~D  ~A  ~A through ~A~%"
            (gethash "id" g) (safe-text (gethash "name" g)) (gethash "person" g)
            (safe-text (gethash "company" g)) (gethash "organisation" g)
            (gethash "role" g) (gethash "status" g) (gethash "through" g))
    (loop for r across (gethash "releases" g) for review = (gethash "review" r) do
      (format t "  Release ~D  #~D b~D  ~A  ~A through ~A~%"
              (gethash "id" r) (gethash "note" r) (gethash "revision" r)
              (safe-text (gethash "title" r)) (gethash "status" r) (gethash "through" r))
      (when review
        (format t "    ~A  ~A: ~A~%" (gethash "day" review) (gethash "decision" review)
                (safe-text (gethash "comment" review)))))))

(defun show-module (event)
  (let ((app (gethash "definition" event)))
    (format t "~A  ~A  v~D  ~A  b~D~:[~;  Home~]~@[  requires ~A~]~%"
            (gethash "id" app) (gethash "label" app) (gethash "version" app)
            (gethash "status" event) (gethash "basis" event) (eql 1 (gethash "home" event))
            (unless (equal (gethash "requires" app) "") (gethash "requires" app)))))

(defun application-command (book args)
  (hypomnema.extensions:load-extensions)
  (when (member (first args) '("module-git" "dev-scan") :test #'equal)
    (unless (and (rest args) (zerop (mod (length (rest args)) 3)))
      (error "Supply one or more ID REV PATH triples."))
    (return-from application-command
      (dolist (row (hypomnema::observe-repositories book
                     (loop for (key rev path) on (rest args) by #'cdddr
                           collect (list (number-arg key) (number-arg rev) path))
                     :systems (equal (first args) "dev-scan")))
        (display-record row t))))
  (destructuring-bind (op &optional a b c) args
    (flet ((cmd (name n &optional (max n)) (and (equal name op) (<= n (1- (length args)) max))))
      (cond
        ((cmd "modules" 0) (mapc #'show-module (hypomnema::module-cards (module-history book))))
        ((cmd "module-info" 1)
         (write-line (json (gethash "definition" (hypomnema::module-entry a (module-history book))))))
        ((cmd "module-history" 0 1)
         (dolist (event (module-history book a)) (write-line (json event))))
        ((or (cmd "module-preview" 1) (cmd "module-install" 1))
         (let* ((definition (hypomnema::parse-module
                             (babel:octets-to-string (hypomnema::file-bytes a 500000) :encoding :utf-8)))
                (key (gethash "id" definition)))
           (dolist (event (funcall (if (equal op "module-preview") #'module-plan #'module-change)
                                   book "install" key :definition definition))
             (write-line (json event)))))
        ((cmd "module-check" 2)
         (unless (equal b "upgrade") (error "Use module-check NAME upgrade."))
         (dolist (event (module-plan book "upgrade" a)) (write-line (json event))))
        ((and (= 2 (length args)) (member op '("module-enable" "module-disable" "module-hide" "module-upgrade"
                                               "module-pin" "module-check" "module-remove") :test #'equal))
         (let* ((check (equal op "module-check"))
                (changes (if check (module-plan book "enable" a) (module-change book (subseq op 7) a))))
           (if changes (mapc #'show-module changes) (write-line "Already enabled."))))
        ((cmd "module-move" 3)
         (let ((row (find-record book (number-arg a))))
           (unless (= (number-arg b) (revision row)) (error 'stale-edit))
           (unless (property row "module") (error "Choose an application record."))
           (display-record (set-record-value book row "state" c) t)))
        ((cmd "module-csl" 0 2)
         (write-line (json (hypomnema::publication-csl book (and a (number-arg a)) (and b (number-arg b))))))
        ((cmd "module-draft" 1 2)
         (display-row (hypomnema::draft-module-report book a (and b (number-arg b)))))
        ((or (cmd "home" 0) (cmd "module-report" 1 2) (cmd "module-json" 0 2) (cmd "module-review" 1 2))
         (let ((data (module-workspace book a (and b (number-arg b)))))
           (cond ((equal op "module-json") (write-line (json data)))
                 (t (dolist (line (hypomnema::lines (module-report data :review-only (equal op "module-review"))))
                      (write-line (safe-text line)))))))
        (t (error "Check the module command and arguments with hypo help."))))))

(defun run-command (book args)
  (let ((end (position "--" args :test #'equal :start (min 5 (length args)))))
    (unless (and end (oddp end) (nth (1+ end) args))
      (error "Use dev-run ID REV PATH build|test [DEP_ID PATH ...] -- PROGRAM [ARG ...]."))
    (let* ((artifact (and (>= end 7) (equal "--artifact" (nth (- end 2) args)) (nth (1- end) args)))
           (key (number-arg (second args)))
           (paths (cons (cons key (fourth args))
                        (loop for (id path) on (subseq args 5 (if artifact (- end 2) end)) by #'cddr
                              collect (cons (number-arg id) path)))))
      (multiple-value-bind (row code)
          (hypomnema::development-run book key (number-arg (third args)) (fifth args) paths (nthcdr (1+ end) args) artifact)
        (display-record row)
        (format t "~A exit ~D~%" (fifth args) code)
        (unless (zerop code) (finish-output) (uiop:quit code))))))

(defun portfolio-command (book op params)
  (let* ((apply-p (equal op "level-apply"))
         (inputs (if apply-p (nthcdr 3 params) params)))
    (unless (member (length inputs) (if apply-p '(3 7) '(0 1 3 7)))
      (error "Use a scope, start and day count, then optionally person, weekdays, minutes and rate."))
    (destructuring-bind (&optional (scope "all") start days person week minutes rate) inputs
      (let ((options (hypomnema::portfolio-options (unless (equal scope "all") (number-arg scope))
                        start (if days (number-arg days) 28) (and person (number-arg person))
                        week (and minutes (number-arg minutes)) rate)))
        (if apply-p
            (display-record (hypomnema::approve-move book options (number-arg (first params))
                                                     (number-arg (second params)) (third params)) t)
            (let ((report (hypomnema::read-portfolio book options)))
              (if (equal op "portfolio-json") (write-line (json report))
                  (dolist (line (hypomnema::portfolio-lines report)) (write-line (safe-text line))))))))))

(defun read-definition (book name)
  (or (gethash name (report-presets))
      (if (uiop:string-prefix-p "saved:" name)
          (let* ((saved (gethash "saved" (hypomnema::report-library book)))
                 (entry (find (number-arg (subseq name 6)) saved :key (lambda (row) (gethash "revision" row)))))
            (unless entry (error "Unknown saved report."))
            (gethash "definition" entry))
          (with-input-from-string (stream (input-file name))
            (let ((data (yason:parse stream :json-nulls-as-keyword t :json-arrays-as-vectors t)))
              (when (peek-char t stream nil) (error "Unexpected text after report definition."))
              (hypomnema::checked-definition data))))))

(defun message-input (name)
  (if (equal name "-")
      (let ((buffer (make-array (1+ hypomnema::+mail-limit+) :element-type '(unsigned-byte 8)))
            (stream (sb-sys:make-fd-stream 0 :input t :element-type '(unsigned-byte 8) :auto-close nil)))
        (subseq buffer 0 (read-sequence buffer stream)))
      (hypomnema::mail-file (uiop:parse-native-namestring name))))

(defun mail-command (book args)
  (cond
    ((and (equal (first args) "list") (<= (length args) 2))
     (multiple-value-bind (notes rows) (library-snapshot book)
       (when (second args)
         (let ((project (find (number-arg (second args)) rows :key #'id)))
           (unless (and project (equal "project" (record-kind project))) (error "Choose a project."))
           (setf notes (record-documents project notes))))
       (dolist (note notes)
         (when (property note "mail/metadata")
           (let ((data (yason:parse (property note "mail/metadata"))))
             (format t "#~D  ~A  ~A  ~A~{  ~A~}~%" (id note) (property note "mail/direction")
                     (safe-text (gethash "date" data)) (safe-text (title note))
                     (loop for part in (gethash "files" data)
                           append (loop for item in (gethash "editions" part) collect (gethash "reference" item)))))))))
    ((and (equal (first args) "import") (second args))
     (let ((options (hypomnema::report-fields)))
       (loop for (flag value) on (cddr args) by #'cddr do
         (unless value (error "Missing correspondence option value."))
         (cond ((member flag '("--project" "--contact" "--organisation") :test #'equal)
                (setf (gethash (subseq flag 2) options) (number-arg value)))
               ((member flag '("--kind" "--direction") :test #'equal)
                (setf (gethash (subseq flag 2) options) value))
               ((equal flag "--follow-up") (setf (gethash "followUp" options) value))
               ((equal flag "--confirm") (setf (gethash "token" options) value))
               (t (error "Unknown correspondence option."))))
       (let ((result (hypomnema::correspondence book (message-input (second args)) options)))
         (if (typep result 'document)
             (format t "#~D  b~D  ~A~%" (id result) (revision result) (safe-text (title result)))
             (write-line (json result))))))
    (t (error "Use correspondence list or correspondence import FILE.eml."))))

(defun main (args)
  (let ((op (first args)) (a (second args)) (b (third args)) (c (fourth args)))
    (when (member op '("help" "--help" "-h") :test #'equal)
      (return-from main (write-line *usage*)))
    (let ((book (open-notebook)))
      (labels ((cmd (name n &optional (max n))
                 (and (equal name op) (<= n (1- (length args)) max)))
               (note () (find-note book (number-arg a)))
               (version () (find-note book (number-arg a) :basis (and b (number-arg b))))
               (line (doc)
                 (or (nth (1- (number-arg b)) (blocks doc)) (error "No such line."))))
        (cond
          ((null args) (hypomnema.extensions:load-extensions) (hypomnema.tui:run book))
          ((or (member op '("modules" "home" "dev-scan") :test #'equal) (uiop:string-prefix-p "module-" op))
           (application-command book args))
          ((equal op "dev-run") (run-command book args))
          ((equal op "correspondence") (mail-command book (rest args)))
          ((cmd "report-library" 0) (write-line (json (hypomnema::report-library book))))
          ((cmd "report-save" 1)
           (write-line (json (hypomnema::save-report-definition book (read-definition book a)))))
          ((or (cmd "report-preview" 1 64) (cmd "report-org" 1 64))
           (let ((data (preview-report book (read-definition book a) :include (cddr args))))
             (if (equal op "report-org") (write-string (report-org data))
                 (write-line (json data)))))
          ((cmd "report-export" 3 66)
           (export-report book (read-definition book a) b c :include (cddddr args)))
          ((cmd "report-review" 2 65)
           (write-line (json (retain-report book (read-definition book a) b :include (cdddr args)))))
          ((cmd "report-history" 0 1) (write-line (json (report-register book (and a (number-arg a))))))
          ((cmd "report-edition" 3 4)
           (unless (eq (equal c "distribute") (not (null (fifth args)))) (error "Specify a recipient only for distribution."))
           (write-line (json (advance-report book (number-arg a) (number-arg b) c (fifth args)))))
          ((cmd "report-copy" 3) (report-copy book (number-arg a) (number-arg b) c))
          ((cmd "report-mail" 4) (report-copy book (number-arg a) (number-arg b) (fifth args) c))
          ((cmd "consult-quote" 5)
           (display-record (hypomnema::quote-rate book (number-arg a) (number-arg b) c
                                                  (number-arg (fifth args)) (sixth args)) t))
          ((cmd "consult-start" 2 3)
           (display-record (hypomnema::start-engagement book (number-arg a) (number-arg b) (and c (number-arg c))) t))
          ((cmd "consult-document" 1 2)
           (write-string (hypomnema::consult-document book (number-arg a) (and b (number-arg b)))))
          ((cmd "consult-draft" 1 2)
           (display-row (hypomnema::consult-document book (number-arg a) (and b (number-arg b)) :save t)))
          ((cmd "consult-pdf" 2 3)
           (format t "Draft PDF saved / b~D~%"
                   (hypomnema::consult-pdf book (number-arg a) b :basis (and c (number-arg c)))))
          ((cmd "consult-number" 2 3)
           (let ((row (hypomnema::reserve-commercial-number book (number-arg a) (number-arg b) c)))
             (display-record row)
             (write-line (hypomnema::commercial-number row))))
          ((cmd "consult-items" 3)
           (display-record (hypomnema::itemise-commercial-record book (number-arg a) (number-arg b)
                                                                 (yason:parse (input-file c))) t))
          ((cmd "consult-edition" 3)
           (let ((row (hypomnema::move-edition book (number-arg a) (number-arg b) c)))
             (display-record row)
             (write-line (property row "consultancy/status"))))
          ((cmd "consult-history" 1)
           (write-line (json (coerce (hypomnema::edition-history book (number-arg a)) 'vector))))
          ((cmd "consult-copy" 2 3)
           (hypomnema::edition-copy book (number-arg a) b :basis (and c (number-arg c))))
          ((cmd "consult-mail" 4)
           (hypomnema::edition-mail book (number-arg a) (number-arg b) c (fifth args))
           (write-line "Unsent draft saved. Check the recipient and attachment before sending."))
          ((cmd "dev-centre" 0 1)
           (let ((queue (hypomnema::command-lines book (and a (number-arg a)))))
             (write-line (first queue))
             (dolist (item (rest queue)) (write-line (safe-text (car item))))))
          ((cmd "dev-runs" 1 2)
           (loop for run across (hypomnema::development-runs book (number-arg a) (and b (number-arg b))) do
             (format t "b~D ~A ~A ~A / exit ~D / ~D ms~@[ / SHA256 ~A~]~%"
                     (gethash "basis" run) (gethash "day" run) (gethash "kind" run) (gethash "result" run)
                     (gethash "exit" run) (gethash "ms" run) (gethash "artifact" run))))
          ((cmd "dev-check" 4)
           (let ((row (hypomnema::observe-artifact book (number-arg a) (number-arg b) c (fifth args))))
             (display-record row)
             (let ((obs (find c (hypomnema::artifact-observations row (hypomnema::recorded-run row "build"))
                              :test #'equal :key (lambda (ob) (gethash "role" ob)))))
               (format t "~A: ~A / SHA256 ~A~%" c (gethash "comparison" obs) (gethash "id" obs)))))
          ((cmd "dev-pause" 3)
           (display-record (hypomnema::pause-session book (number-arg a) (number-arg b) c) t))
          ((or (cmd "dev-plan" 0 1) (cmd "dev-impact" 1 2) (cmd "dev-changes" 1 2) (cmd "dev-system" 1 2))
           (dolist (text (cond ((equal op "dev-system")
                                (hypomnema::system-plan book a (and b (number-arg b))))
                               ((equal op "dev-changes")
                                (hypomnema::development-changes book (number-arg a) (and b (number-arg b))))
                               ((equal op "dev-impact")
                                (hypomnema::build-plan book (number-arg a) (and b (number-arg b))))
                               (t (hypomnema::build-plan book nil (and a (number-arg a))))))
             (write-line (safe-text text))))
          ((cmd "portal-list" 0) (portal-list book))
          ((cmd "portal-log" 0 1)
           (let ((guest (and a (number-arg a))))
             (loop for row across (gethash "events" (portal-register book))
                   when (or (not guest) (eql guest (gethash "guest" row))) do (write-line (json row)))))
          ((cmd "portal-preview" 1)
           (let ((doc (note)))
             (format t "#~D b~D  ~A~%" (id doc) (revision doc) (safe-text (title doc)))
             (dolist (block (blocks doc)) (write-line (safe-text (source block))))))
          ((cmd "portal-grant" 4)
           (let ((g (portal-grant book (number-arg a) (number-arg b) c (fifth args))))
             (format t "Guest ~D  ~A / ~A  ~A through ~A~%" (gethash "id" g) (safe-text (gethash "name" g))
                     (safe-text (gethash "company" g)) c (fifth args))))
          ((cmd "portal-share" 4)
           (let ((r (portal-share book (number-arg a) (number-arg b) (number-arg c) (fifth args))))
             (format t "Release ~D  guest ~D  #~D b~D  through ~A~%"
                     (gethash "id" r) (gethash "guest" r) (gethash "note" r)
                     (gethash "revision" r) (gethash "through" r))))
          ((cmd "portal-revoke" 1) (portal-revoke book (number-arg a)) (write-line "Access revoked."))
          ((cmd "portal-withdraw" 1) (portal-withdraw book (number-arg a)) (write-line "Release withdrawn."))
          ((or (cmd "research" 0 1) (cmd "research-json" 0 1))
           (let ((data (hypomnema::read-research book (and a (number-arg a)))))
             (if (equal op "research-json") (write-line (json data))
                 (dolist (line (hypomnema::research-lines data)) (write-line (safe-text line))))))
          ((cmd "refs-import" 2 3)
           (let ((review (hypomnema::reference-import book a b c)))
             (loop for message across (gethash "messages" review) do (write-line (safe-text message)))
             (format t "~D ~A~%" (gethash "count" review) (if c "imported" "to import"))
             (unless c (format t "Review token: ~A~%" (gethash "token" review)))))
          ((cmd "refs-export" 1 3)
           (write-line (hypomnema::research-export book a (and b (not (equal b "all")) (number-arg b))
                                                   (and c (number-arg c)))))
          ((cmd "manuscript" 1 2)
           (write-string (hypomnema::manuscript-org (hypomnema::manuscript-document book (number-arg a)
                                                                                     (and b (number-arg b))))))
          ((cmd "manuscript-draft" 1 2)
           (display-row (hypomnema::manuscript-draft book (number-arg a) (and b (number-arg b)))))
          ((cmd "manuscript-pdf" 2 3)
           (format t "Exported draft b~D~%" (hypomnema::manuscript-pdf book (number-arg a) b (and c (number-arg c)))))
          ((or (cmd "finance" 0 5) (cmd "finance-json" 0 5) (cmd "finance-actuals" 2))
           (let ((data (hypomnema::read-finance book
                         :scenario (and a (not (equal a "all")) (number-arg a)) :at b
                         :delay (if c (parse-integer c) 0)
                         :stop (when (and (fifth args) (not (equal (fifth args) "all"))) (parse-integer (fifth args)))
                         :horizon (when (sixth args) (number-arg (sixth args)))
                         :actual-now (equal op "finance-actuals"))))
             (if (equal op "finance-json") (write-line (json data))
                 (dolist (line (hypomnema::finance-lines data)) (write-line (safe-text line))))))
          ((member op '("portfolio" "portfolio-json" "level-apply") :test #'equal)
           (portfolio-command book op (rest args)))
          ((or (cmd "capacity" 0 4) (cmd "capacity-json" 0 4))
           (let ((data (read-capacity book :scope (and a (not (equal a "all")) (number-arg a))
                                           :from b :days (if c (number-arg c) 28) :at (fifth args))))
             (if (equal op "capacity-json") (write-line (json data))
                 (dolist (line (capacity-lines data)) (write-line (safe-text line))))))
          ((or (cmd "forecast" 0 3) (cmd "forecast-json" 0 3) (cmd "forecast-save" 2))
           (let ((data (read-forecast book :scope (and a (not (equal a "all")) (number-arg a))
                                     :at (unless (equal op "forecast-save") b) :compare c)))
             (cond ((equal op "forecast-json") (write-line (json data)))
                   ((equal op "forecast-save")
                    (display-row (save-forecast book data b))
                    (format t "Baseline b~D~%" (gethash "basis" data)))
                   (t (dolist (line (forecast-lines data)) (write-line (safe-text line)))))))
          ((or (cmd "report" 0 3) (cmd "report-json" 0 3))
           (let ((report (read-report book :scope (and a (not (equal a "all")) (number-arg a))
                                      :at b :compare c)))
             (if (equal op "report-json") (write-line (json report))
                 (progn (when (plusp (length (gethash "scope" report)))
                          (write-line (safe-text (gethash "scope" report))))
                        (dolist (line (report-lines report)) (write-line (safe-text line)))))))
          ((or (member op '("requests" "request") :test #'equal)
               (uiop:string-prefix-p "request-" op)) (request-command book args))
          ((or (member op '("record" "records" "note-records" "work" "work-add") :test #'equal)
               (uiop:string-prefix-p "record-" op))
           (record-command book args))
          ((cmd "desktop-stdio" 0) (hypomnema.desktop:serve book))
          ((cmd "dev-resume" 1 2)
           (when (and b (not (equal b "register"))) (error "Use dev-resume REPOSITORY [register]."))
           (dolist (line (if b (hypomnema::resume-development book (number-arg a) (mnemosyne-catalog *standard-input*))
                             (hypomnema::resume-development book (number-arg a))))
             (write-line (safe-text line))))
          ((cmd "dev-catalog" 0)
           (loop for (key name decisions) in (mnemosyne-catalog *standard-input*) do
             (format t "#~D  ~A~%" key (safe-text name))
             (loop for (label entry) in decisions do (format t "  #~D  ~A~%" entry label))))
          ((cmd "dev-link" 2 3)
           (display-row (link-development book (note)
                          (mnemosyne-reference (mnemosyne-catalog *standard-input*)
                                               (number-arg b) (and c (number-arg c))))))
          ((cmd "dev-sextant" 4)
           (display-row (link-development book (note)
                          (sextant-location b (number-arg c) (number-arg (fifth args))))))
          ((cmd "dev-caline" 1 2)
           (let* ((doc (note)) (text (read-line *standard-input*))
                  (ref (caline-excerpt text))
                  (review (ironclad:byte-array-to-hex-string
                           (ironclad:digest-sequence :sha256
                             (babel:string-to-octets
                              (json (list (namestring (notebook-path book)) (id doc) (revision doc) text))
                              :encoding :utf-8)))))
             (when (peek-char nil *standard-input* nil) (error "Expected just one copied line."))
             (cond ((null b)
                    (display-row doc)
                    (write-line (safe-text text))
                    (format t "Not saved. To retain this line in notebook history, repeat with review code: ~A~%" review))
                   ((equal b review) (display-row (link-development book doc ref)))
                   (t (error "The excerpt or destination changed. Preview again.")))))
          ((cmd "dev-links" 1 2)
           (loop for (nil text key) in (development-links (version)) do
             (format t "#~D  ~A~%" key (safe-text text))))
          ((cmd "dev-unlink" 2) (display-row (unlink-development book (note) (number-arg b))))
          ((cmd "migrate" 2 3)
           (hypomnema::migrate book a b c (lambda (line) (write-line (safe-text line)))))
          ((or (cmd "commands" 0) (cmd "views" 0))
           (hypomnema.extensions:load-extensions)
           (dolist (entry (if (equal op "views") (hypomnema.extensions:views) (hypomnema.extensions:commands)))
             (format t "~A  ~A~%" (safe-text (hypomnema.extensions:identifier entry))
                     (safe-text (hypomnema.extensions:label entry)))))
          ((cmd "view" 1)
           (hypomnema.extensions:load-extensions)
           (display-list (hypomnema.extensions:invoke (hypomnema.extensions:find-view a) (documents book))))
          ((cmd "run" 1 2)
           (hypomnema.extensions:load-extensions)
           (display-row (hypomnema.extensions:invoke (hypomnema.extensions:find-command a)
                                                      book (and b (find-note book (number-arg b))))))
          ((cmd "keygen" 1) (new-key a) (write-line "Private key created. Keep a separate secure copy."))
          ((cmd "backup" 0 1)
           (dolist (file (backup-notebook book (hypomnema::archive-key book) a (uiop:getenv "HYPO_NAS")))
             (when file (format t "Verified ~A~%" file))))
          ((cmd "verify" 1) (format t "Verified b~D~%" (verify-archive a (hypomnema::archive-key book))))
          ((cmd "restore-copy" 2) (format t "Restored ~A~%" (restore-copy a (hypomnema::archive-key book) b)))
          ((cmd "copy-without" 2) (format t "Created ~A~%" (copy-without book (number-arg a) b)))
          ((cmd "export-all" 1) (format t "Exported ~D documents.~%" (export-library book a)))
          ((cmd "attachments" 1) (dolist (name (attachments (note))) (write-line (safe-text name))))
          ((cmd "extract" 3) (extract-file (note) b c))
          ((cmd "list" 0) (display-list (documents book)))
          ((cmd "search-json" 0)
           (let ((query (string-trim '(#\Space #\Tab) (read-line))))
             (write-line (json (map 'vector #'hypomnema.desktop::brief
                                    (unless (equal query "") (search-notes (documents book) query)))))))
          ((or (cmd "duplicate" 3) (cmd "detach" 3))
           (let ((n (note)))
             (unless (= (number-arg b) (revision n)) (error 'stale-edit))
             (display-row (if (equal op "detach") (detach-file book n c)
                              (duplicate-note book n c (or (property n "collection") "")
                                               (or (property n "tags") ""))))))
          ((cmd "trash" 0) (display-list (trashed-notes book)))
          ((cmd "trash" 2) (display-row (move-to-trash book (number-arg a) (number-arg b))))
          ((cmd "untrash" 2) (display-row (restore-from-trash book (number-arg a) (number-arg b))))
          ((cmd "search" 1) (display-list (library-filter (documents book) a)))
          ((cmd "orphans" 0) (display-list (library-filter (documents book) ":orphans")))
          ((cmd "save-search" 2) (save-search book a b))
          ((cmd "saved" 1) (display-list (library-filter (documents book)
                                           (or (second (assoc a (saved-searches book) :test #'equal))
                                               (error "No such search.")))))
          ((cmd "agenda" 0) (display-list (agenda book)))
          ((cmd "archived-events" 0)
           (dolist (entry (documents book :query :archived))
             (format t "#~D  restore b~A  ~A~%" (id entry) (property entry "event/archived") (safe-text (title entry)))))
          ((cmd "pipeline" 0) (display-pipeline (documents book) nil))
          ((cmd "contacts" 0) (display-contacts (documents book)))
          ((or (cmd "crm" 1) (cmd "crm-project" 1))
           (display-crm book (number-arg a) (equal op "crm-project")))
          ((cmd "follow-ups" 0) (display-pipeline (documents book) t))
          ((or (cmd "month" 0 1) (cmd "week" 0 1))
           (mapc (lambda (line) (write-line (safe-text line)))
                 (calendar-lines (documents book) (or a (today)) (equal op "week"))))
          ((cmd "ics" 0) (export-calendar book *standard-output*))
          ((or (cmd "import-ics" 1 2) (cmd "caldav" 1 2))
           (unless (member b '(nil "apply") :test #'equal) (error "Expected apply."))
           (let ((result (import-calendar book (if (equal op "caldav") (caldav-data a) (input-file a))
                                          :preview (not b))))
             (if b (display-list result) (dolist (name result) (write-line (safe-text name))))))
          ((cmd "reminders" 0 1)
           (unless (member a '(nil "notify") :test #'equal) (error "Expected notify."))
           (dolist (text (reminders book :notify (and a #'notify-reminder)))
             (unless a (write-line (safe-text text)))))
          ((or (cmd "dashboard" 0) (cmd "dashboard-json" 0))
           (let ((data (read-dashboard book)))
             (if (equal op "dashboard-json") (write-line (json data))
                 (dolist (line (hypomnema::dashboard-lines data)) (write-line (safe-text line))))))
          ((cmd "today-json" 0)
           (write-line (json (map 'vector #'hypomnema.desktop::plan-row (day-plan (documents book))))))
          ((cmd "today" 0)
           (let ((plan (day-plan (documents book))))
             (unless plan (write-line "Nothing scheduled for today."))
             (loop for (group doc date item) in plan
                   do (format t "~A  #~D  ~A  ~A~%" group (id doc) (or date "")
                              (safe-text (if item (format nil "~A / ~A" (title doc) (source item))
                                             (plan-summary doc date)))))))
          ((cmd "history" 1) (display-list (history book (number-arg a))))
          ((cmd "backlinks" 1) (display-list (backlinks book (note))))
          ((cmd "topics" 0 1)
           (let ((all (documents book)))
             (display-list (if a (topic-members all (note)) (topics all)))))
          ((cmd "links" 1)
           (loop for link in (web-links (note)) for i from 1
                 do (format t "~D  ~A~@[  ~A~]~%" i (run-url link)
                            (unless (equal (run-url link) (run-text link)) (safe-text (run-text link))))))
          ((cmd "open-link" 2)
           (let ((link (nth (1- (number-arg b)) (web-links (note)))))
             (unless link (error "No such web link. Try hypo links ~A." a))
             (hypomnema.tui:open-web-url (run-url link))))
          ((cmd "show" 1 2) (display-source (version)))
          ((cmd "outline" 1) (display-source (note) :outline t))
          ((cmd "export" 1 2) (export-org (version)))
          (t
           (display-row
            (cond
              ((cmd "capture" 1) (create-note book a))
              ((or (cmd "contact" 1 4) (cmd "organisation" 1 3) (cmd "facility" 1 4) (cmd "resource" 1 4))
               (save-contact book nil a (if (equal op "contact") "person" op)
                             :email (or b "") :phone (or c "")
                             :organisation (and (fifth args) (number-arg (fifth args)))))
              ((cmd "relate" 3) (set-relationship book (note) b (unless (equal c "-") (number-arg c))))
              ((cmd "crm-review" 6) (apply #'review-entry book (note) (cddr args)))
              ((cmd "log-contact" 2) (log-contact book (note) b))
              ((cmd "opportunity" 1 5)
               (save-opportunity book nil a :contact (or b "") :stage (or c "")
                                 :type (or (fifth args) "") :value (or (sixth args) "")))
              ((cmd "follow-up" 3 5)
               (add-follow-up book (note) b c :time (or (fifth args) "") :lead (or (sixth args) "")))
              ((cmd "topic" 1) (ensure-topic book a))
              ((or (cmd "join" 2) (cmd "leave" 2))
               (set-topic book (note) (find-note book (number-arg b)) (equal op "join")))
              ((cmd "attach" 2) (attach-file book (note) b))
              ((cmd "detach" 2) (update-properties book (note) (list (concatenate 'string "attachment/" b) nil)))
              ((cmd "journal" 0 1) (daily-note book (or a (today))))
              ((cmd "done" 1 2) (hypomnema::toggle-occurrence book (note) (or b (today))))
              ((cmd "task" 3)
               (let ((doc (note))) (schedule-item book doc (line doc) (unless (equal c "-") c))))
              ((cmd "ack" 2) (respond-to-reminder book (note) b nil))
              ((cmd "snooze" 3) (respond-to-reminder book (note) b (number-arg c)))
              ((cmd "skip" 2) (hypomnema::change-occurrence book (note) b :skip))
              ((cmd "reset-date" 2) (hypomnema::change-occurrence book (note) b :reset))
              ((cmd "reschedule" 3 4) (hypomnema::change-occurrence book (note) b :move c (fifth args)))
              ((cmd "from" 2) (from-template book (note) b))
              ((or (cmd "tags" 2) (cmd "collection" 2))
               (update-properties book (note) (list op (unless (equal "-" b) b))))
              ((or (cmd "favorite" 1) (cmd "pin" 1) (cmd "template" 1))
               (toggle-flag book (note) op))
              ((cmd "recover" 1) (hypomnema::recover-copy book (note)))
              ((cmd "restore" 2) (restore-revision book (note) (number-arg b)))
              ((cmd "archive-event" 2) (hypomnema::archive-event book (note) (number-arg b)))
              ((cmd "note" 1 2) (create-note book a :text (input (or b ""))))
              ((cmd "append" 2) (append-text book (note) (input b)))
              ((cmd "check" 2) (add-item book (note) b))
              ((cmd "rename" 2) (rename-note book (note) b))
              ((cmd "schedule" 2 7)
               (set-plan book (note) (if (equal b "-") "" (format nil "~{~A~^ ~}" (cddr args)))))
              ((and (cmd "link" 2 3) (or c (find #\: b)))
               (append-text book (note) (web-reference b c)))
              ((cmd "link" 2) (link-note book (note) (find-note book (number-arg b))))
              ((cmd "edit" 3) (let ((doc (note))) (edit-block book doc (line doc) c)))
              ((cmd "toggle" 2)
               (let* ((doc (note)) (item (line doc)))
                 (unless (typep item 'check-item) (error "Choose a checklist line."))
                 (toggle-item book doc item)))
              (t (error "Unknown command or wrong arguments. Try hypo help."))))))))))

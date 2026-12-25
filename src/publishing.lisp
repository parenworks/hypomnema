(in-package #:hypomnema)

(defun report-bytes (text)
  (babel:string-to-octets text :encoding :utf-8))

(defun report-digest (bytes)
  (ironclad:byte-array-to-hex-string (ironclad:digest-sequence :sha256 bytes)))

(defun report-layout ()
  (asdf:system-relative-pathname :hypomnema/core "src/report.typ"))

(defun report-letterhead (spec)
  (when (equal "letterhead" (gethash "layout" spec))
    (or (consult-letterhead) (error "Install letterhead.typ or choose the standard layout."))))

(defun report-template-id (spec)
  (let ((head (report-letterhead spec)))
    (format nil "v1/~A/~A~@[/~A~]" (gethash "layout" spec)
            (report-digest (file-bytes (report-layout)))
            (when head (report-digest (file-bytes head))))))

(defun preview-report (book definition &key include)
  "Explicitly named additional sources are independent snapshots, not part of the saved definition."
  (let* ((spec (checked-definition definition))
         (data (report-fields "definition" spec "template" (report-template-id spec)
                              "sources" (report-sources book spec include))))
    (setf (gethash "token" data) (report-digest (report-bytes (json data))))
    data))

(defun checked-preview (book spec token include)
  (let ((data (preview-report book spec :include include)))
    (unless (equal token (gethash "token" data)) (error 'stale-edit))
    data))

(defun org-cell (text)
  ;; A note title is a table cell, not a directive, macro, formula or link.
  (with-output-to-string (out)
    (loop for c across text do
      (case c
        (#\| (write-string "\\vert{}" out))
        ((#\[ #\] #\{ #\} #\< #\> #\@ #\\ #\$)
         (format out "\\char~D{}" (char-code c)))
        (t (write-char (if (member (sb-unicode:general-category c) '(:cc :cf :zl :zp)) #\Space c) out))))))

(defun report-org (data &optional (reference "DRAFT"))
  (let ((spec (gethash "definition" data)))
    (with-output-to-string (out)
      (format out "#+title: ~A~%#+options: toc:nil~%#+hypomnema: ~A / ~A~%~%Audience: ~A / Filter: ~A / Scope: ~A~%"
              (org-cell (gethash "title" spec)) reference (gethash "template" data)
              (gethash "audience" spec) (gethash "filter" spec)
              (if (zerop (gethash "scope" spec)) "all" (gethash "scope" spec)))
      (loop for source across (gethash "sources" data) do
        (format out "~%* ~A / ~A b~D~%~A~%~@[Compared with ~A~%~]"
                (org-cell (gethash "name" source)) (gethash "day" source) (gethash "basis" source)
                (gethash "window" source) (gethash "before" source))
        (let ((note (gethash "briefing" source)))
          (when note
            (format out "~%Briefing: #~D b~D / ~A~%" (gethash "id" note) (gethash "revision" note)
                    (org-cell (gethash "title" note)))
            (loop for line across (gethash "lines" note) for text = (gethash "text" line)
                  do (cond ((plusp (gethash "heading" line)) (format out "~%** ~A~%" (org-cell text)))
                           ((plusp (length text)) (format out ": ~A~%" text))
                           (t (terpri out))))))
        (loop for section across (gethash "sections" source)
              for previous = (gethash "before-count" section) do
          (format out "~%** ~A~%" (gethash "label" section))
          (if (zerop (gethash "available" section))
              (format out "Application not enabled.~%")
              (format out "~D selected / ~D need attention / ~D overdue / ~D excluded~%"
                      (gethash "count" section) (gethash "attention" section)
                      (gethash "overdue" section) (gethash "excluded" section)))
          (when (plusp (length (gethash "breakdown" section)))
            (format out "Stages / ~A~%" (org-cell (gethash "breakdown" section))))
          (when previous
            (if (zerop (gethash "before-available" section))
                (format out "Previously not enabled.~%")
                (format out "Previously: ~D selected / ~D need attention / ~D overdue~%"
                        previous (gethash "before-attention" section) (gethash "before-overdue" section))))
          (when (plusp (+ (length (gethash "rows" section)) (length (gethash "removed" section))))
            (format out "~%| Source | Item | Status | Due | Change |~%|---+---+---+---+---|~%")
            (dolist (set '("rows" "removed"))
              (loop for row across (gethash set section #()) do
                (format out "| #~D b~D | ~A | ~A | ~A ~A | ~A |~%"
                        (gethash "id" row) (gethash "revision" row) (org-cell (gethash "title" row))
                        (org-cell (gethash "status" row)) (gethash "date" row) (gethash "time" row)
                        (if (equal set "removed") "Left selection" (org-cell (gethash "change" row ""))))))))))))

(defun report-pdf (data reference)
  (let* ((layout (report-layout)) (head (report-letterhead (gethash "definition" data)))
         (input (report-fields "reference" reference "report" data))
         (source (consult-typst-source input layout head)))
    (prog1 (compile-typst-pdf source (uiop:pathname-directory-pathname (or head layout)))
      (unless (equal (gethash "template" data) (report-template-id (gethash "definition" data)))
        (error 'stale-edit)))))

(defun export-report (book spec token path &key include)
  (let ((data (checked-preview book spec token include)))
    (write-new-bytes path
      (cond ((string-equal "pdf" (pathname-type path)) (report-pdf data "DRAFT"))
            ((string-equal "org" (pathname-type path)) (report-bytes (report-org data)))
            (t (error "Choose a new .org or .pdf file."))))))

;; Edition IDs are transaction numbers, like guest releases. The immutable
;; payload is stored once, separately from the small searchable register.
(defun publishing-events (view kind)
  (sort (loop for ref in (tx:view-lookup-value view :note/kind kind)
              for row = (tx:view-pull view (d:datom-e ref))
              collect (yason:parse (getf row :line/text) :json-arrays-as-vectors t))
        #'> :key (lambda (event) (gethash "revision" event))))

(defun save-report-definition (book spec)
  (with-store (writer view book)
    (let ((entry (report-fields "revision" (1+ (tx:basis-tx-id view)) "definition" (checked-definition spec))))
      (tx:transact writer (list (d:make-datom :definition :note/kind "report-definition")
                                (d:make-datom :definition :line/text (json entry))))
      entry)))

(defun report-library (book)
  (with-store (writer view book)
    (report-fields "presets" (report-presets)
                   "saved" (coerce (publishing-events view "report-definition") 'vector)
                   "history" (coerce (publishing-events view "report-event") 'vector))))

(defun report-register (book &optional edition)
  (with-store (writer view book)
    (coerce (loop for entry in (publishing-events view "report-event")
                  when (or (not edition) (eql edition (gethash "edition" entry))) collect entry) 'vector)))

(defun record-report-event (writer view entry &optional payload)
  (setf (gethash "revision" entry) (1+ (tx:basis-tx-id view))
        (gethash "day" entry) (today) (gethash "actor" entry) "owner")
  (tx:transact writer
    (append (list (d:make-datom :event :note/kind "report-event")
                  (d:make-datom :event :line/text (json entry)))
            (when payload
              (list (d:make-datom :payload :note/kind "report-file")
                    (d:make-datom :payload :note/revision (gethash "edition" entry))
                    (d:make-datom :payload :line/text payload)))))
  entry)

(defun retain-report (book spec token &key include)
  "Freeze both formats from the reviewed projection. Do not hold a writer while running Typst."
  (when (and include (not (notebook-key book)))
    (error "Retain combined editions in an encrypted notebook."))
  (let* ((data (checked-preview book spec token include))
         (basis (with-store (writer view book) (tx:basis-tx-id view)))
         (key (1+ basis)) (ref (format nil "R-~6,'0D" key))
         (org (report-org data ref)) (pdf (report-pdf data ref)))
    (when (> (length pdf) (* 4 1024 1024)) (error "Retained PDF exceeds 4 MiB."))
    (let* ((payload (json (report-fields "snapshot" data "org" org
                                         "pdf" (cl-base64:usb8-array-to-base64-string pdf))))
           (entry (report-fields "edition" key "reference" ref "title" (gethash "title" spec)
                                 "action" "review" "status" "review" "token" token
                                 "sha256" (report-digest pdf) "digest" (report-digest (report-bytes payload)))))
      (checked-preview book spec token include)
      (with-store (writer view book)
        (unless (= basis (tx:basis-tx-id view)) (error 'stale-edit))
        (record-report-event writer view entry payload)))))

(defun current-edition (view key expected)
  (let ((event (find key (publishing-events view "report-event") :key (lambda (e) (gethash "edition" e)))))
    (unless event (error "Unknown report edition."))
    (unless (eql expected (gethash "revision" event)) (error 'stale-edit))
    event))

(defun edition-payload (view entry)
  (let* ((text (loop for ref in (tx:view-lookup-value view :note/revision (gethash "edition" entry))
                     for row = (tx:view-pull view (d:datom-e ref))
                     when (equal (getf row :note/kind) "report-file") return (getf row :line/text))))
    (unless (and text (equal (report-digest (report-bytes text)) (gethash "digest" entry)))
      (error "Cannot verify retained snapshot."))
    (let* ((payload (yason:parse text :json-arrays-as-vectors t))
           (pdf (cl-base64:base64-string-to-usb8-array (gethash "pdf" payload))))
      (unless (equal (gethash "sha256" entry) (report-digest pdf)) (error "Cannot verify report PDF."))
      (values payload pdf))))

(defun advance-report (book key expected action &optional recipient)
  (with-store (writer view book)
    (let* ((entry (current-edition view key expected))
           (state (gethash "status" entry))
           (next (cond ((and (equal state "review") (equal action "approve")) "approved")
                       ((and (equal state "approved") (equal action "issue")) "issued")
                       ((and (member state '("review" "approved") :test #'equal) (equal action "withdraw")) "withdrawn")
                       ((and (equal state "issued") (equal action "supersede")) "superseded")
                       ((and (equal state "issued") (equal action "distribute")) "issued")
                       (t (error "Invalid report transition.")))))
      (edition-payload view entry)
      (remhash "recipient" entry)
      (when (equal action "distribute") (setf (gethash "recipient" entry) (reference-text recipient 254)))
      (setf (gethash "action" entry) action (gethash "status" entry) next)
      (record-report-event writer view entry))))

(defun report-copy (book key expected path &optional recipient)
  "Extract the exact retained file, or prepare an unsent message for an issued edition."
  (with-store (writer view book)
    (let* ((entry (current-edition view key expected)) (type (pathname-type path)))
      (multiple-value-bind (payload pdf) (edition-payload view entry)
        (cond (recipient
               (unless (and (string-equal type "eml") (equal "issued" (gethash "status" entry)))
                 (error "Choose an issued report and a new .eml filename."))
               (write-pdf-mail path (mail-address (gethash "from" (business-profile))) (mail-address recipient)
                               "Report" (gethash "reference" entry) (gethash "title" entry) pdf))
              ((string-equal type "pdf") (write-new-bytes path pdf))
              ((string-equal type "org") (write-new-bytes path (report-bytes (gethash "org" payload))))
              ((string-equal type "json") (write-new-bytes path (report-bytes (json (gethash "snapshot" payload)))))
              (t (error "Choose a new PDF, Org or JSON file.")))))))

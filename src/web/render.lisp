(in-package #:hypomnema.web)

(defparameter *sections*
  '(("All notes" :notes) ("Today" :sun) ("Calendar" :calendar) ("Agenda" :agenda)
    ("Follow-ups" :event) ("Pipeline" :folder) ("Contacts" :contacts) ("Requests" :notes)
    ("Checklists" :list) ("Favorites" :star) ("Journal" :journal)))

(defun icon (name)
  (let ((path (ecase name
                (:notes "M5 3h14v18H5z M8 3v18 M11 8h5 M11 12h4")
                (:contacts "M15 8a3 3 0 1 1-6 0 3 3 0 1 1 6 0M5 20a7 7 0 0 1 14 0")
                (:sun "M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1")
                (:moon "M20.8 14A9 9 0 0 1 10 3.2 9 9 0 1 0 20.8 14Z")
                (:calendar "M3 6h18v15H3zM3 10h18M7 3v5m10-5v5M7 14h2m3 0h2m-7 3h2")
                (:agenda "M4 4h16v16H4zM8 8h1m3 0h5M8 12h1m3 0h5M8 16h1m3 0h5")
                (:prev "M15 5l-7 7 7 7")
                (:next "M9 5l7 7-7 7")
                (:event "M3 5h18v16H3zM3 9h18M7 3v4m10-4v4M12 12v6M9 15h6")
                (:list "M3 6l2 2 3-4m3 2h10M3 13l2 2 3-4m3 2h10M4 20h2m5 0h10")
                (:star "M12 2l3 6.5 7 1-5 5 1 7-6-3.5-6 3.5 1-7-5-5 7-1z")
                (:journal "M12 6Q7 3 2 5v14q5-2 10 1 5-3 10-1V5q-5-2-10 1v14")
                (:folder "M2 5h8l2 3h10v12H2z")
                (:pin "M9 3h9l-1 7 3 4H6l3-4zM13 14v7")
                (:plus "M12 5v14M5 12h14")
                (:search "M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0M15 15l6 6")
                (:edit "M4 16L17 3l4 4L8 20l-5 1zM14 6l4 4")
                (:back "M10 5l-7 7 7 7M3 12h18")
                (:check "M5 12l5 5L20 6")
                (:lock "M5 10h14v11H5zM8 10V7a4 4 0 0 1 8 0v3M12 14v3"))))
    (format nil "<svg viewBox='0 0 24 24' aria-hidden='true'><path d='~A'/></svg>" path)))

(defun appearance ()
  (spinneret:with-html-string
    (:div :class "appearance" :role "group" :aria-label "Appearance"
     (:button :type "button" :data-theme-choice "light" :aria-label "Light mode" :title "Light mode"
       (:raw (icon :sun)))
     (:button :type "button" :data-theme-choice "dark" :aria-label "Dark mode" :title "Dark mode"
       (:raw (icon :moon))))))

(defun record-navigation (view rows)
  (spinneret:with-html-string
    (dolist (row rows)
      (:button :class (when (equal (record-key row) (view-section view)) "active")
               :data-on-click "/act" :data-param-op "section" :data-param-arg (record-key row)
        (:raw (icon :folder)) (format nil "~A #~D" (title row) (id row))
        (:small (length (record-links row "document")))))))

(defun sidebar (view)
  (let ((folders (sort (remove-duplicates
                        (loop for n in (view-notes view) for path = (property n "collection")
                              when path collect path) :test #'equal) #'string-lessp)))
    (spinneret:with-html-string
      (:aside
       (:div :class "brand" (:img :src "/mark.svg" :alt "" :width 34 :height 30) "Hypomnema")
       (:div :class "create-actions"
        (:button :class "primary create" :data-on-click "/act" :data-param-op "new"
          (:raw (icon :plus)) "New note")
        (:button :class "new-event" :data-on-click "/act" :data-param-op "event"
          (:raw (icon :event)) "New event"))
       (:nav :aria-label "Library"
        (:h2 "Workspace")
        (loop for (name glyph) in *sections* do
          (:button :class (when (equal name (view-section view)) "active")
                   :data-on-click "/act" :data-param-op "section" :data-param-arg name
            (:raw (icon glyph)) name
            (unless (equal name "Calendar") (:small (length (section-notes view name))))))
        (:button :class (when (equal "Projects" (view-section view)) "active")
                 :data-on-click "/act" :data-param-op "section" :data-param-arg "Projects"
          (:raw (icon :folder)) "Projects")
        (:button :class (when (equal "Reports" (view-section view)) "active")
                 :data-on-click "/act" :data-param-op "section" :data-param-arg "Reports"
          (:raw (icon :list)) "Reports")
        (:button :class (when (equal "Applications" (view-section view)) "active")
                 :data-on-click "/act" :data-param-op "section" :data-param-arg "Applications"
          (:raw (icon :folder)) "Applications")
        (when (some #'development-links (view-notes view))
          (:button :data-on-click "/act" :data-param-op "section" :data-param-arg "Development links"
            (:raw (icon :notes)) "Development links"))
        (when (view-records view)
          (:h2 "Records")
          (:raw (record-navigation view (view-records view)))
          (dolist (v (hypomnema.extensions:record-views))
            (:h2 (hypomnema.extensions:label v))
            (:raw (record-navigation view (ignore-errors (hypomnema.extensions:invoke v (view-records view)))))))
        (:h2 "Topics")
        (loop for page in (topics (view-notes view)) for key = (topic-key page) do
          (:button :class (when (equal key (view-section view)) "active")
                   :data-on-click "/act" :data-param-op "section" :data-param-arg key
           (:raw (icon :journal)) (title page) (:small (length (topic-members (view-notes view) page)))))
        (:form :class "new-topic" :id "new-topic" :data-on-submit "/act" :data-form-only "true" :data-param-op "topic"
         (:input :name "name" :aria-label "New topic" :placeholder "New topic" :required t :maxlength 120)
         (:button :aria-label "Create topic" (:raw (icon :plus))))
        (when folders
          (:h2 "Collections")
          (loop for name in folders for key = (concatenate 'string "@" name) do
            (:button :class (when (equal key (view-section view)) "active")
                     :data-on-click "/act" :data-param-op "section" :data-param-arg key
              (:raw (icon :folder)) name))))
       (:footer (:raw (icon :lock)) "Private notebook")))))

(defun note-preview (note notes)
  (let* ((first (find-if (lambda (s) (plusp (length s))) (blocks note) :key #'source))
         (text (if first (hypomnema.presentation:preview-line first notes) "Empty note")))
    (subseq text 0 (min 100 (length text)))))

(defun reminder-label (lead)
  (if (zerop (parse-integer lead)) "Reminder at start"
      (format nil "Reminder ~A min before" lead)))

(defun directory-html (view notes selected)
  (let ((section (view-section view)) (index (hypomnema::record-index (view-notes view))))
    (spinneret:with-html-string
      (:section :class "directory" :aria-label "Notes"
       (:header
        (:div :class "directory-title"
         (:h1 (let ((page (or (section-record view section) (topic-for (view-notes view) section))))
                (if page (title page) (string-left-trim "@" section))))
         (:raw (appearance)))
        (:label :class "search" (:raw (icon :search))
         (:input :type "search" :aria-label "Search notes" :placeholder "Search notes"
                 :maxlength 120 :value (view-query view) :data-on-input "/act" :data-debounce 150
                 :data-param-op "search" :data-param-arg section)
         (:kbd "/"))
        (when (equal section "Journal")
          (:button :class "plain" :data-on-click "/act" :data-param-op "daily" "Open today's journal")))
       (:div :class "entries"
        (let ((row (section-record view section)))
          (when row
            (:div :class "record-summary"
             (:strong (format nil "~A #~D" (record-kind row) (id row)))
             (loop for (name nil text) in (hypomnema::record-fields row) do
               (:div (format nil "~A: ~A" name text)))
             (loop for (role key) in (record-links row)
                   for target = (find key (view-records view) :key #'id) when target do
               (:button :class "topic-member" :data-on-click "/act" :data-param-op "section"
                        :data-param-arg (record-key target)
                 (format nil "~A: ~A #~D" role (title target) key))))))
        (unless notes (:p :class "muted" "No matching notes."))
        (dolist (note notes)
          (:button :class (if (eq selected note) "entry current" "entry")
                   :data-on-click "/act" :data-param-op "open" :data-param-arg (id note)
            (:strong (when (property note "pin") (:raw (icon :pin))) (title note))
            (when (opportunity-p note)
              (:span (format nil "~{~A~^ / ~}" (remove nil (hypomnema::opportunity-fields note index)))))
            (when (contact-kind note)
              (:span (if (equal "person" (contact-kind note)) "Contact" (string-capitalize (contact-kind note)))
                     (format nil "~@[ / ~A~]  #~D" (hypomnema::contact-name note index "organisation") (id note))))
            (when (property note "follow-up")
              (let ((parent (hypomnema::follow-up-parent note (view-notes view)))
                    (day (follow-up-day note)))
                (:span (when parent (title parent))
                  (when day (format nil "  ~A ~A" (cond ((string< day (view-day view)) "Overdue")
                                                         ((equal day (view-day view)) "Today") (t "Upcoming")) day)))))
            (:span
             (if (scheduled note)
                 (let ((lead (property note "reminder")))
                   (format nil "~A~@[ / ~A~]" (or (hypomnema::event-range note) "All day")
                           (when lead (reminder-label lead))))
                 (note-preview note (view-notes view))))
            (when (or (checklist-p note) (scheduled note) (property note "favorite"))
              (:small
               (multiple-value-bind (done total) (progress note)
                 (when (plusp total) (:raw (icon :list)) (format nil "~D/~D" done total)))
               (when (scheduled note) (:raw (icon :calendar)) (scheduled note))
               (when (property note "favorite") (:raw (icon :star))))))))))))

(defun tool (note op label glyph &optional active)
  (spinneret:with-html-string
    (:button :type "button" :class (if active "tool marked" "tool") :aria-label label :title label
             :data-on-click "/act" :data-param-op op :data-param-id (id note) :data-param-rev (revision note)
      (:raw (icon glyph)) (when (equal op "edit") "Edit"))))

(defvar *web-documents* nil)

(defun file-copy-url (path note)
  (let* ((name (subseq path (1+ (or (position #\/ path :from-end t) -1))))
         (entry (assoc (concatenate 'string "attachment/" name) (properties note) :test #'equal))
         (document (assoc path *web-documents* :test #'equal)))
    (cond (entry (format nil "/attachment/~D/~D/~D" (id note) (revision note) (third entry)))
          (document (format nil "/document/~A" (second document))))))

(defun run-html (run note)
  (let* ((kind (gethash "kind" run)) (text (gethash "text" run)) (url (gethash "url" run))
         (html (spinneret:with-html-string
                 (cond
                   ((equal kind "link")
                    (:a :href url :title url :target "_blank" :rel "noopener noreferrer"
                        :referrerpolicy "no-referrer" text))
                   ((equal kind "wiki")
                    (:button :type "button" :class "note-link" :title url :data-on-click "/act"
                             :data-param-op "open" :data-param-arg (gethash "target" run)
                             :data-anchor (gethash "anchor" run) text))
                   ((equal kind "file")
                    (:button :type "button" :class "file-link" :title url :data-path url
                             :data-copy (file-copy-url url note) :aria-haspopup "dialog" text))
                   ((equal kind "code") (:code text))
                   (t (:span text))))))
    (loop for mark across (gethash "marks" run "") do
      (setf html (spinneret:with-html-string
                   (ecase mark
                     (#\* (:strong (:raw html))) (#\/ (:em (:raw html))) (#\+ (:s (:raw html)))))))
    html))

(defun runs-html (runs note)
  (let ((spinneret:*suppress-inserted-spaces* t) (*print-pretty* nil))
    (with-output-to-string (out)
      (loop for run across runs do (write-string (run-html run note) out)))))

(defun block-html (row block note)
  (let* ((runs (gethash "runs" row))
         (html (if runs (runs-html runs note)
                   (spinneret:with-html-string (:span (gethash "text" row)))))
         (key (id block)))
    (spinneret:with-html-string
      (typecase block
        (heading (:h3 :data-block key :class (when (> (depth block) 1) "sub") (:raw html)))
        (check-item
         (let ((done (checked-p block)))
           (:div :class (if done "task checked" "task") :data-block key
            (:button :class "item" :role "checkbox" :aria-label (block-content block)
                     :aria-checked (if done "true" "false")
                     :data-on-click "/act" :data-param-op "toggle" :data-param-arg key
                     :data-param-id (id note) :data-param-rev (revision note)
             (:span (when done (:raw (icon :check)))))
            (:div :class "task-label" (:raw html)
             (when (item-day note block) (:small (format nil "   /   ~A" (item-day note block))))))))
        (t (:div :class "line" :data-block key (:raw html)))))))

(defun table-row-html (row note ruled)
  (let ((cells (gethash "cells" row)) (header (gethash "tableHeader" row)))
    (spinneret:with-html-string
      (:tr :class (when ruled "ruled") :data-block (gethash "id" row)
       (loop for i below (length (gethash "columns" row))
             for html = (if (< i (length cells)) (runs-html (aref cells i) note) "") do
               (if header (:th :scope "col" (:raw html)) (:td (:raw html))))))))

(defun table-html (rows start end note)
  (spinneret:with-html-string
    (:div :class "org-table" :tabindex "0" :role "region" :aria-label "Table"
     (:table
      (when (gethash "tableHeader" (aref rows start))
        (:thead
         (loop for i from start below end for row = (aref rows i)
               while (gethash "tableHeader" row) do (:raw (table-row-html row note nil)))))
      (:tbody
       (loop for i from start below end for row = (aref rows i)
             when (and (gethash "cells" row) (not (gethash "tableHeader" row))) do
               (:raw (table-row-html row note (and (> i start) (gethash "tableRule" (aref rows (1- i))))))))))))

(defun note-body-html (note notes)
  (let* ((*print-pretty* nil)
         (blocks (coerce (blocks note) 'vector))
         (rows (hypomnema.presentation:presentation-blocks blocks notes)))
    (flet ((table-p (row) (or (gethash "cells" row) (gethash "tableRule" row))))
      (with-output-to-string (out)
        (loop with i = 0 while (< i (length rows)) for row = (aref rows i) do
          (if (table-p row)
              (let ((end (or (position-if-not #'table-p rows :start i) (length rows))))
                (write-string (table-html rows i end note) out)
                (setf i end))
              (progn
                (write-string (block-html row (aref blocks i) note) out)
                (incf i))))))))

(defun schedule-label (note)
  (let ((lead (property note "reminder")))
    (format nil "~A~@[ at ~A~]~@[ / ~A~]~@[ through ~A~]~@[ / due ~A~]~@[ / ~A~]~@[ / ~A~]"
            (scheduled note) (hypomnema::event-range note) (property note "repeat") (property note "until") (property note "deadline")
            (when lead (reminder-label lead)) (property note "calendar"))))

(defun note-heading (note)
  (multiple-value-bind (done total) (progress note)
    (let ((kind (cond ((property note "journal") "Journal entry")
                      ((plusp total) "Checklist")
                      ((scheduled note) "Event")
                      (t "Note"))))
      (spinneret:with-html-string
        (:header :class "note-heading"
         (:div :class "heading-copy"
          (:div :class "eyebrow" kind)
          (:h1 (title note))
          (:div :class "metadata"
           (:span (format nil "Revision ~D" (revision note)))
           (unless (plusp total)
             (:span (format nil "~D word~:P" (hypomnema::block-word-count (blocks note)))))
           (when (property note "tags") (:span (property note "tags"))))
          (when (plusp total)
            (:div :class "progress"
             (:progress :value done :max total :aria-label "Checklist progress")
             (format nil "~D of ~D complete" done total))))
         (:img :class "threads" :src "/threads.webp" :width 1200 :height 720 :alt "")
         (when (scheduled note)
           (:button :class "schedule-link" :data-on-click "/act" :data-param-op "schedule"
                    :data-param-id (id note) :data-param-rev (revision note)
             (:raw (icon :calendar)) (schedule-label note))))))))

(defun crm-details (note all rows)
  (let ((index (hypomnema::record-index all)))
    (spinneret:with-html-string
      (:div :class "metadata"
       (loop for field in (hypomnema::opportunity-fields note index)
             for label in '("Contact" "Stage" "Type" "Potential value" "Organisation" "Facility")
             when field do (:span (format nil "~A: ~A" label field)))
       (loop for key in hypomnema::*review-fields* for value = (property note key)
             for label in '("Evidence" "Reviewed" "Source" "Relevance" "Next step")
             when value do (:span (format nil "~A: ~A" label value)))
       (when (contact-kind note)
         (when (property note "crm/email") (:span (property note "crm/email")))
         (when (property note "crm/phone") (:span (property note "crm/phone")))))
      (:div :class "topic-links"
       (dolist (p (crm-projects note rows))
         (:button :data-on-click "/act" :data-param-op "section" :data-param-arg (record-key p)
           (:raw (icon :folder)) (work-label p)))
       (dolist (record (append (loop for key in hypomnema::*directory-links*
                                     for target = (gethash (property note key) index)
                                     when target collect target)
                               (when (contact-kind note) (related-records note all))))
         (:button :class "crm-link" :data-on-click "/act" :data-param-op "open" :data-param-arg (id record)
           (:raw (icon (if (contact-kind record) :contacts :folder))) (title record) (format nil " #~D" (id record))))
       (loop for action in (follow-ups all)
             when (equal (princ-to-string (id note)) (property action "follow-up")) do
               (:button :data-on-click "/act" :data-param-op "open" :data-param-arg (id action)
                 (:raw (icon :calendar)) (follow-up-day action) " " (title action)))))))

(defun reading-pane (note calendar all rows)
  (spinneret:with-html-string
    (:article :id (format nil "reading-~D" (id note))
     (:header :class "toolbar"
      (:button :class "back" :aria-label (if calendar "Back to calendar" "Back to notes")
               :data-on-click "/act" :data-param-op "back"
        (:raw (icon :back)) (when calendar (:span "Calendar")))
      (:span :class "category" (or (property note "collection") "Notebook"))
      (:raw (appearance))
      (:raw (tool note "favorite" "Favorite" :star (property note "favorite")))
      (:raw (tool note "pin" "Pin" :pin (property note "pin")))
      (:raw (tool note "schedule" "Schedule" :calendar (scheduled note)))
      (:raw (tool note "edit" "Edit" :edit)))
     (:div :class "paper"
      (:div :class "writing"
       (:raw (note-heading note))
       (when (property note "request/state")
         (:section :class "request-copy"
          (:h2 (property note "request/subject"))
          (:p (property note "request/from") " / " (or (request-stage note) (property note "request/state")))
          (:p (property note "request/category") " " (or (property note "request/due") "")
              " / " (property note "request/route"))
          (:pre (property note "request/message"))
          (:pre (property note "request/log"))
          (:small "Use Requests in the desktop or CLI to decide. Editing this note changes annotations only.")))
       (when (crm-entry-p note) (:raw (crm-details note all rows)))
       (let ((parent (hypomnema::follow-up-parent note all)))
         (when parent
           (:button :class "topic-member" :data-on-click "/act" :data-param-op "open" :data-param-arg (id parent)
             (:raw (icon :notes)) (title parent))))
       (when rows
         (:details :class "record-members"
          (:summary "Linked records")
          (:div :class "topic-links"
           (dolist (row rows)
             (:button :data-on-click "/act" :data-param-op "record-link" :data-param-id (id note)
                      :data-param-rev (revision note) :data-param-arg (id row) :data-param-basis (revision row)
                      :aria-pressed (if (find (id note) (record-links row "document") :key #'second) "true" "false")
               (format nil "~A: ~A #~D" (record-kind row) (title row) (id row)))))))
       (when (development-links note)
         (:details :class "development"
          (:summary "Development links")
          (loop for (nil text) in (development-links note) do (:p text))))
       (when (topics all)
         (:div :class "topic-links"
          (loop for page in (topics all) unless (= (id note) (id page)) do
            (:button :data-on-click "/act" :data-param-op "membership" :data-param-id (id note)
                     :data-param-rev (revision note) :data-param-arg (topic-key page)
                     :aria-pressed (if (in-topic-p note page) "true" "false")
             (:raw (icon (if (in-topic-p note page) :check :plus))) (title page)))))
       (:raw (note-body-html note all))
       (when (topic-p note)
         (:h3 "Linked documents")
         (dolist (member (topic-members all note))
           (:button :class "topic-member" :data-on-click "/act" :data-param-op "open"
                    :data-param-arg (id member) (:raw (icon :notes)) (title member))))
       (:form :class "append" :data-on-submit "/act" :data-form-only "true" :data-param-op "append"
              :id (format nil "add-~D-~D" (id note) (revision note))
              :data-param-id (id note) :data-param-rev (revision note)
        (:input :name "item" :type "text" :required t :maxlength 1000 :aria-label "Checklist item"
                :placeholder "Add a checklist item")
        (:button :aria-label "Add item" (:raw (icon :plus)))))))))

(defun calendar-fields (view note)
  (let* ((options (calendar-options view))
         (name (if note (property note "calendar") (and (calendar-p view) (view-calendar-filter view))))
         (colour (or (cdr (assoc name options :test #'equal)) "mint")))
    (spinneret:with-html-string
      (:label "Calendar"
       (:input :name "calendar" :type "text" :list "calendars" :maxlength 80 :autocomplete "off"
               :placeholder "Choose or type a name" :value (or name ""))
       (:datalist :id "calendars"
        (loop for (title . shade) in options do
          (:option :value title :data-colour shade (string-capitalize shade)))))
      (:label "Calendar colour"
       (:span :class "colour-picker" :data-colour colour
        (:select :name "colour"
         (dolist (shade *colours*)
           (:option :value shade :selected (equal shade colour) (string-capitalize shade))))))
      (:p :class "full calendar-hint" "Name a new calendar to choose its colour, or reuse an existing one."))))

(defun schedule-fields (note view)
  (flet ((value (name) (or (and note (property note name)) "")))
    (spinneret:with-html-string
      (:div :class "schedule-form"
       (:div :class "eyebrow" "Calendar")
       (:h1 (if note "Schedule" "New event"))
       (when note (:p (title note)))
       (:div :class "fields"
        (unless note
          (:label :class "full" "Event title"
           (:input :type "text" :name "title" :placeholder "What's happening?"
                   :required t :maxlength 300 :pattern ".*\\S.*" :data-fluxion-draft "event-title")))
        (:label "Date"
         (:input :name "date" :type "date" :required (null note) :min "1900-01-01" :max "9999-12-31"
                 :value (cond (note (or (scheduled note) ""))
                              ((calendar-p view) (calendar-date view)) (t (today)))))
        (:label "Time (optional)"
         (:input :name "time" :type "time" :value (or (view-event-time view) (value "time"))))
        (:label "Duration (minutes)"
         (:input :name "duration" :type "number" :min 1 :inputmode "numeric" :placeholder "No end time"
                 :value (or (and note (property note "time") (hypomnema::event-duration note)) "")))
        (:output :class "end-preview" :aria-live "polite")
        (:raw (calendar-fields view note))
        (:div :class "full reminder"
         (:label "Reminder (minutes before)"
          (:input :name "lead" :type "number" :min 0 :max 10080 :inputmode "numeric"
                  :placeholder "None" :value (value "reminder")))
         (:div :class "presets" :role "group" :aria-label "Reminder presets"
          (loop for (minutes label) in '(("" "None") ("0" "At start") ("15" "15 min")
                                          ("30" "30 min") ("60" "1 hour") ("1440" "1 day"))
                do (:button :type "button" :data-minutes minutes label)))
         (:output :class "alarm-preview" :aria-live "polite"))
        (:label "Repeat"
         (:select :name "repeat"
          (dolist (choice '("" "daily" "weekly" "monthly" "yearly"))
            (:option :value choice :selected (equal choice (value "repeat"))
              (if (equal choice "") "Never" (string-capitalize choice))))))
        (:label "Repeat through (optional)"
         (:input :name "until" :type "date" :min "1900-01-01" :max "9999-12-31" :value (value "until")))
        (:label "Deadline (optional)"
         (:input :name "deadline" :type "date" :min "1900-01-01" :max "9999-12-31"
                 :value (value "deadline"))))
       (:p :class "muted" "Leave the time blank for an all-day event. All-day reminders count back from 09:00 local time."
        (when note " Clear all fields to remove the schedule."))))))

(defun form-html (view)
  (let* ((note (view-original view)) (serial (view-form-id view)) (copy (view-conflict view))
         (schedule (member (view-editor view) '(:schedule :event))))
    (spinneret:with-html-string
      (:form :class "editor" :id (format nil "editor-~D" serial)
             :data-on-submit "/act" :data-form-only "true" :data-param-arg serial
             :data-param-op (if copy "copy" "save")
       (:header :class "toolbar"
        (:button :type "button" :data-on-click "/act" :data-param-op "cancel"
                 :data-param-arg serial (:raw (icon :back)) "Cancel")
        (:span :class "category")
        (:raw (appearance))
        (unless (and schedule copy)
          (:button :class "primary" :type "submit"
            (cond (copy "Save as copy") ((eq (view-editor view) :event) "Create event") (t "Save")))))
       (:div :class "writing"
        (if schedule (:raw (schedule-fields note view))
            (progn
              (:input :class "title" :type "text" :name "title" :required t :maxlength 300
                      :value (if note (title note) "") :placeholder "Untitled note" :aria-label "Title"
                      :data-fluxion-draft (format nil "title-~D" serial))
              (:div :class "inline-tools" :role "group" :aria-label "Inline formatting"
               (:button :type "button" :data-mark "*" :title "Bold" (:strong "B"))
               (:button :type "button" :data-mark "/" :title "Italic" (:em "I"))
               (:button :type "button" :data-mark "=" :title "Code" "Code")
               (:button :type "button" :data-mark "link" :title "Insert web link (Ctrl+K)" "Insert link"))
              (:textarea :name "body" :aria-label "Note source" :maxlength 200000
                         :placeholder "Start writing. Use * for a heading and - [ ] for a task."
                         :data-fluxion-draft (format nil "source-~D" serial)
                ;; HTML drops the first newline immediately after <textarea>.
                (if note (format nil "~%~A" (source note)) "")))))))))

(defun work-card (item)
  (let* ((row (getf item :row)) (lane (getf item :lane))
         (next (cond ((equal lane "ready") "doing") ((equal lane "doing") "done")
                     ((equal lane "done") "ready"))))
    (spinneret:with-html-string
      (:div :class "work-card" :data-lane lane
       (:small (string-capitalize (getf item :category)) " / " lane)
       (:button :class "work-title" :data-on-click "/act" :data-param-op "section"
                :data-param-arg (record-key row) (work-label row))
       (dolist (key '(:projects :assignees))
         (when (getf item key)
           (:p (format nil "~{~A~^, ~}" (mapcar #'work-label (getf item key))))))
       (when (getf item :blocked)
         (:p :class "waiting" "Waiting for "
          (format nil "~{~A~^, ~}" (mapcar #'work-label (getf item :blocked)))))
       (:div :class "work-end"
        (:span :class (when (getf item :overdue) "waiting") (or (getf item :due) "Undated"))
        (when next
          (:button :data-on-click "/act" :data-param-op "work-state"
                   :data-param-arg (id row) :data-param-basis (revision row) :data-param-state next
            (cond ((equal next "doing") "Start") ((equal next "done") "Done") (t "Reopen")))))))))

(defun scope-options (view scope)
  (spinneret:with-html-string
    (:div :class "work-options"
     (dolist (row (cons nil (work-scopes (view-records view))))
       (:button :data-on-click "/act" :data-param-op "work-scope" :data-param-arg (if row (id row) 0)
                :aria-pressed (if (eql (and row (id row)) scope) "true" "false")
         (if row (format nil "~A / ~A" (record-kind row) (work-label row)) "All work"))))))

(defun report-html (view)
  (let* ((scope (view-work-scope view))
         (frozen (view-frozen-report view))
         (data (or frozen (snapshot-report (view-notes view) (view-records view) (view-day view) scope)))
         (before (gethash "before" data)))
    (spinneret:with-html-string
      (:section :class "project-plan report"
       (:div :class "work-end" (:h1 "Reports")
        (:span (if frozen (format nil "Snapshot ~A b~D  ~A" (gethash "day" data) (gethash "basis" data)
                                  (gethash "scope" data))
                   (format nil "Live ~A" (view-day view))))
        (:raw (appearance)))
       (:raw (scope-options view scope))
       (:form :class "work-options" :id "report-dates" :data-on-submit "/act" :data-form-only "true" :data-param-op "report"
        (:input :name "at" :placeholder "As of (date or b123)" :aria-label "As of" :maxlength 24)
        (:input :name "compare" :placeholder "Compare with" :aria-label "Compare with" :maxlength 24)
        (:button :type "submit" "Snapshot")
        (:button :type "button" :data-on-click "/act" :data-param-op "section" :data-param-arg "Reports" "Live"))
       (when before (:p (format nil "Compared with ~A b~D" (gethash "day" before) (gethash "basis" before))))
       (:div :class "report-counts"
        (loop for (label key total) in '(("Work done" "done" "total") ("Milestones" "reached" "milestones")
                                        ("Open work" "open") ("Blocked" "blocked") ("Open actions" "actions")
                                        ("Overdue" "overdue") ("Pending requests" "pending")) do
          (:div :class "work-card" :data-metric key
           (:small label)
           (:strong (format nil "~D~@[ / ~D~]" (gethash key data) (and total (gethash total data))))
           (when before (:span (format nil "~@D" (- (gethash key data) (gethash key before))))))))
       (loop for row across (gethash "items" data) do
         (:div :class "work-card" :data-lane (gethash "state" row)
          (:small (gethash "kind" row) " / " (gethash "state" row) "  " (gethash "due" row)
                  (when (plusp (gethash "late" row)) (:span " Overdue")))
          (if (or frozen (plusp (gethash "record" row)))
              (:div :class "work-title" (format nil "~A #~D" (gethash "title" row) (gethash "id" row)))
              (:button :class "work-title" :data-on-click "/act" :data-param-op "open"
                       :data-param-arg (gethash "id" row) (gethash "title" row)))
          (:p (gethash "detail" row))))))))

(defun forecast-html (data)
  (spinneret:with-html-string
    (:section :class "forecast"
     (:h2 (format nil "~A to ~A / ~D critical" (gethash "start" data) (gethash "finish" data)
                  (gethash "critical" data)))
     (loop for p across (gethash "projects" data) do (:p (gethash "text" p)))
     (loop for issue across (gethash "conflicts" data) do (:p :class "waiting" "Over capacity: " issue))
     (loop for cost across (gethash "costs" data) do (:p cost))
     (loop for card across (gethash "items" data) for slack = (gethash "float" card) do
       (:article :class "work-card" :data-critical (if (zerop slack) "yes" "no")
        (:div :class "work-end"
         (:button :class "work-title" :data-on-click "/act" :data-param-op "section"
                  :data-param-arg (format nil "record/~D" (gethash "id" card))
                  (gethash "title" card))
         (:strong (if (zerop slack) "Critical" (format nil "Float: ~D" slack))))
        (:small (format nil "~A to ~A / ~D% / ~A" (gethash "start" card)
                        (gethash "finish" card) (gethash "percent" card) (gethash "lane" card)))
        (:svg :viewbox "0 0 1000 10" :preserveaspectratio "none" :aria-hidden "true"
         (:rect :y "0" :height "10"
                :x (floor (* 1000 (gethash "offset" card)) (gethash "span" data))
                :width (max 1 (floor (* 1000 (gethash "span" card)) (gethash "span" data)))))
        (:p :class (when (plusp (gethash "late" card)) "waiting") (gethash "detail" card)))))))

(defun capacity-html (data)
  (spinneret:with-html-string
    (:section :class "capacity"
     (:h2 (gethash "start" data) " to " (gethash "end" data))
     (:p (format nil "~D min free / ~D min over / ~D person-day~:P over capacity"
                 (gethash "free" data) (gethash "excess" data) (gethash "conflicts" data)))
     (when (zerop (length (gethash "people" data)))
       (:p "Link a member or assign work to see capacity."))
     (loop for person across (gethash "people" data) do
       (:details :class "work-card"
        (:summary (gethash "name" person)
                  (format nil " #~D / ~D of ~D min booked / ~D outside / ~D free / ~D over"
                          (gethash "id" person) (gethash "booked" person) (gethash "capacity" person)
                          (gethash "outside" person) (gethash "free" person) (gethash "excess" person)))
        (loop for day across (gethash "days" person) when (plusp (gethash "booked" day)) do
          (:p :class (when (plusp (gethash "excess" day)) "waiting")
              (gethash "date" day) " / " (gethash "booked" day) " of " (gethash "capacity" day) " min"
              (loop for item across (gethash "work" day) do
                (:br) (gethash "title" item) (when (plusp (gethash "outside" item)) " (outside)"))))))
     (loop for item across (gethash "unassigned" data) do
       (:p :class "waiting" "Unassigned: " (gethash "title" item))))))

(defun project-html (view)
  (let* ((mode (view-work-mode view)) (scope (view-work-scope view))
         (items (work-plan (view-records view) scope (view-day view))))
    (spinneret:with-html-string
      (:section :class "project-plan"
       (:div :class "work-end"
        (:h1 "Projects")
        (:span (format nil "~D / ~D done" (count "done" items :test #'equal :key (lambda (i) (getf i :lane)))
                       (length items)))
        (:raw (appearance)))
       (:div :class "work-options"
        (dolist (key '("list" "board" "schedule" "forecast" "capacity"))
          (:button :data-on-click "/act" :data-param-op "work-mode" :data-param-arg key
                   :aria-pressed (if (equal key mode) "true" "false") (string-capitalize key))))
       (:raw (scope-options view scope))
       (when scope
         (let ((entries (project-directory scope (view-records view) (view-notes view)))
               (actions (follow-ups (view-notes view))))
           (when entries
             (:details :class "project-directory"
              (:summary (format nil "Contacts and opportunities (~D)" (length entries)))
              (dolist (n entries)
                (let ((action (hypomnema::next-action n actions)))
                  (:button :data-on-click "/act" :data-param-op "open" :data-param-arg (id n)
                    (work-label n)
                    (:small (if action (format nil "~A  ~A" (follow-up-day action) (title action))
                                (or (property n "crm/next") ""))))))))))
       (unless items (:p "No work here yet. Add work to a project in the desktop or with hypo work-add."))
       (cond ((equal mode "forecast")
              (when items (:raw (forecast-html (forecast (view-records view) (view-day view) scope)))))
             ((equal mode "capacity")
              (:raw (capacity-html (hypomnema::capacity-report (view-records view) scope (view-day view) nil nil 28))))
             (t
              (:div :class (format nil "work-groups ~A" mode)
               (loop for (heading . entries) in (work-groups items mode) do
                 (:section
                  (:h2 (string-capitalize heading) " / " (length entries))
                  (dolist (item entries) (:raw (work-card item))))))))))))

(defun command-centre-html (review)
  (let ((queue (hypomnema::command-queue review)))
    (when queue
      (spinneret:with-html-string
        (:div :class "dev-centre"
         (:table
          (:caption "Development command centre")
          (:thead (:tr (dolist (heading '("Repository" "Branch" "Git" "Build" "Tests" "Next action"))
                         (:th :scope "col" heading))))
          (:tbody
           (dolist (card queue)
             (:tr
              (:th :scope "row"
               (:button :data-on-click "/act" :data-param-op "section"
                        :data-param-arg (format nil "record/~D" (gethash "id" card)) (gethash "title" card)))
              (dolist (key '("branch" "git" "buildStatus" "testStatus" "action"))
                (:td (or (gethash key card) "?"))))))))))))

(defun review-html (review)
  (spinneret:with-html-string
    (:details :class "specialist"
     (:summary (format nil "~A / ~D need attention" (gethash "title" review) (gethash "attention" review)))
     (loop for total across (gethash "pipeline" review #()) do (:p (:strong total)))
     (loop for card across (gethash "cards" review) do
       (:article :class "work-card" :data-attention (gethash "attention" card)
        (:div :class "work-end"
         (:button :data-on-click "/act" :data-param-op "section"
                  :data-param-arg (format nil "record/~D" (gethash "id" card)) (gethash "title" card))
         (:strong (gethash "status" card)))
        (:p (gethash "summary" card))
        (loop for line across (gethash "details" card) do (:p line))
        (:div :class "work-end"
         (loop for ref across (gethash "related" card) do
           (:button :data-on-click "/act" :data-param-op "section"
                    :data-param-arg (format nil "record/~D" (gethash "id" ref)) (gethash "label" ref)))))))))

(defun applications-html (view)
  (let* ((events (view-app-events view)) (active (hypomnema::active-modules events))
         (key (view-app-key view)) (selected (find key active :test #'equal :key #'hypomnema::module-key))
         (apps (hypomnema::application-home events (view-records view) (view-day view) key (view-notes view))))
    (spinneret:with-html-string
      (:section :class "project-plan applications"
       (:div :class "work-end" (:h1 "Applications") (:raw (appearance)))
       (:div :class "work-options"
        (dolist (entry (cons nil active))
          (:button :data-on-click "/act" :data-param-op "app-view"
                   :data-param-arg (if entry (hypomnema::module-key entry) "0")
                   :aria-pressed (if (eq selected entry) "true" "false")
            (if entry (gethash "label" (gethash "definition" entry)) "Home"))))
       (unless active (:p "Enable an application in the desktop or with hypo module-enable."))
       (when selected
         (:form :class "work-options" :id "app-new" :data-on-submit "/act" :data-form-only "true" :data-param-op "app-new"
          (:select :name "kind" :aria-label "Record type"
           (loop for entity across (gethash "entities" (gethash "definition" selected))
                 for kind = (gethash "kind" entity) do (:option :value kind kind)))
          (:input :name "title" :placeholder "Name" :aria-label "Name" :maxlength 300 :required t)
          (:button :type "submit" "New record")))
       (loop for app across apps do
         (:section :class "app-grid" :data-app (gethash "id" app)
          (:div :class "work-end" (:h2 (gethash "label" app))
           (:span (format nil "~D open / ~D overdue" (gethash "open" app) (gethash "late" app))))
          (let ((review (gethash "review" app)))
            (when (and selected (equal key "development") review)
              (:raw (or (command-centre-html review) "")))
            (when (and review (plusp (length (gethash "cards" review)))) (:raw (review-html review))))
          (loop for total across (gethash "totals" app) do (:p total))
          (loop for item across (gethash "items" app) do
            (:div :class "work-card"
             (:small (format nil "~A / ~A  ~A" (gethash "kind" item) (gethash "state" item) (gethash "due" item)))
             (:button :class "work-title" :data-on-click "/act" :data-param-op "section"
                      :data-param-arg (format nil "record/~D" (gethash "id" item)) (gethash "title" item))
             (loop for link across (gethash "links" item) do (:p link))
             (:div :class "work-end"
              (:span :class (when (plusp (gethash "late" item)) "waiting") (gethash "advice" item))
              (when (and (plusp (gethash "ready" item)) (plusp (length (gethash "next" item))))
                (:button :data-on-click "/act" :data-param-op "app-step" :data-param-arg (gethash "id" item)
                         :data-param-basis (gethash "revision" item) :data-param-state (gethash "next" item)
                  (format nil "Next: ~A" (gethash "next" item)))))))))))))

(defmethod fx:render ((component workspace))
  (let* ((view (fx:cell-value (state component))) (notes (matching-notes view))
         (note (selected-note view notes)) (editing (view-editor view))
         (calendar (calendar-p view)) (reading (and note (view-reading view)))
         (projects (member (view-section view) '("Projects" "Reports" "Applications") :test #'equal)))
    (spinneret:with-html-string
      (:div :id "workspace" :data-calendar (when calendar "true")
            :data-projects (when projects "true")
            :class (cond (editing "editing") (reading "reading"))
       (:raw (sidebar view))
       (unless (or calendar projects) (:raw (directory-html view notes note)))
       (:main
        (:div :role "status" :class (if (view-notice view) "notice" "silent") (or (view-notice view) ""))
        (cond (editing (:raw (form-html view)))
              ((equal "Reports" (view-section view)) (:raw (report-html view)))
              ((equal "Applications" (view-section view)) (:raw (applications-html view)))
              (projects (:raw (project-html view)))
              ((and calendar (not reading)) (:raw (calendar-html view)))
              (note (:raw (reading-pane note calendar (view-notes view) (view-records view))))
              (t (:section :class "empty"
                  (:img :class "threads" :src "/threads.webp" :width 1200 :height 720 :alt "")
                  (:h1 (if (view-notes view) "Nothing here yet" "Your notebook"))
                  (:p (if (view-notes view) "Choose another view or start a new note."
                          "A place for your writing, lists and plans."))
                  (if (member (view-section view) '("Today" "Agenda") :test #'equal)
                      (:button :class "primary" :data-on-click "/act" :data-param-op "event"
                        (:raw (icon :event)) "New event")
                      (:button :class "primary" :data-on-click "/act" :data-param-op "new"
                        (:raw (icon :plus)) "New note"))))))))))

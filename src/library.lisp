(in-package #:hypomnema)

(defun toggle-flag (book note flag)
  (update-properties book note (list flag (unless (property note flag) "yes"))))

;; A topic is a writable index page. Membership belongs to the document,
;; so renaming the page never rewrites its members or their Org source.
(defun topic-p (note) (and note (property note "topic")))

(defun topics (all)
  (sort (loop for note in all when (topic-p note) collect note) #'string-lessp :key #'title))

(defun ensure-topic (book name)
  (let ((name (string-trim '(#\Space #\Tab) (single-line name))))
    (with-local-lock ((format nil "~A.topics.lock" (notebook-path book)))
      (or (find name (topics (documents book)) :key #'title :test #'string-equal)
          (create-note book name :fields '(("topic" "yes")))))))

(defun topic-key (page)
  (unless (topic-p page) (error "Choose a topic page."))
  (format nil "topic/~D" (id page)))

(defun topic-for (all key)
  (when (and key (uiop:string-prefix-p "topic/" key))
    (find key (topics all) :test #'equal :key #'topic-key)))

(defun topic-fields (page)
  (when page (list (list (topic-key page) "yes"))))

(defun in-topic-p (note page)
  (property note (topic-key page)))

(defun topic-members (all page)
  (loop for n in all when (in-topic-p n page) collect n))

(defun set-topic (book note page member-p)
  (when (= (id page) (id note)) (error "A topic cannot contain itself."))
  (let ((key (topic-key page)))
    (change-note book note
      (lambda (current)
        (property-changes (id current) (properties current) (list (list key (when member-p "yes"))))))))

(defun daily-note (book &optional (day (today)))
  (valid-date day)
  (with-local-lock ((format nil "~A.journal.lock" (notebook-path book)))
    (or (find day (documents book) :test #'equal :key (lambda (n) (property n "journal")))
        (create-note book (format nil "Journal / ~A" day)
                     :text (format nil "* Today~%~%* Notes~%~%* Reflection~%")
                     :fields (list (list "journal" day) (list "collection" "Journal"))))))

(defun from-template (book template title)
  (create-note book title
               :text (cl-ppcre:regex-replace-all "\\{\\{date\\}\\}" (source template) (today))))

(defun optional-line (value)
  (unless (equal value "") (single-line value)))

(defun organize-note (book note title collection tags)
  (single-line title)
  (let ((changes (list (list "collection" (optional-line collection)) (list "tags" (optional-line tags)))))
    (change-note book note
      (lambda (current)
        (append (unless (equal title (title current))
                  (list (d:make-datom (id current) :note/title title)))
                (property-changes (id current) (properties current) changes))))))

(defun duplicate-note (book note title collection tags)
  "Copy content, not workflow identity, alarms, task dates or sharing grants."
  (single-line title)
  (with-store (writer view book)
    (let ((current (materialize view (id note))))
      (unless (= (revision current) (revision note)) (error 'stale-edit))
      (insert-document writer view title (source current) nil
        (list* (list "collection" (optional-line collection)) (list "tags" (optional-line tags))
               (loop for (name value) in (properties current)
                     when (or (uiop:string-prefix-p "attachment/" name)
                              (uiop:string-prefix-p "topic/" name))
                       collect (list name value)))))))

(defun move-collection (book selections collection)
  "Check every (ID revision) before submitting one transaction."
  (let ((value (optional-line collection)))
    (unless (and selections (= (length selections) (length (remove-duplicates selections :key #'first))))
      (error "Choose distinct notes."))
    (with-store (writer view book)
      (let ((facts
              (loop for (key expected) in selections
                    for current = (materialize view key)
                    for changes = (property-changes key (properties current) (list (list "collection" value)))
                    unless (eql expected (revision current)) do (error 'stale-edit)
                    when changes append
                      (list* (d:make-datom key :note/previous expected)
                             (d:make-datom key :note/revision (1+ (tx:basis-tx-id view))) changes))))
        (when facts (tx:transact writer facts))))))

(defun saved-searches (book)
  (with-store (writer view book)
    (global-properties view)))

(defun save-search (book name query)
  (single-line name)
  (single-line query)
  (with-store (writer view book)
    (let ((facts (property-changes 0 (global-properties view) (list (list name query)))))
      (when facts (tx:transact writer facts)))))

(defun under-path (prefix path)
  (and path (or (string-equal prefix path)
                (uiop:string-prefix-p (concatenate 'string (string-downcase prefix) "/")
                                      (string-downcase path)))))

(defun library-filter (all query)
  (when (equal query ":contacts") (return-from library-filter (contacts all)))
  (when (equal query ":pipeline") (return-from library-filter (pipeline all)))
  (when (equal query ":follow-ups") (return-from library-filter (follow-ups all)))
  (let ((linked (when (equal query ":orphans")
                  (loop for n in all append (remove (id n) (targets n all)))))
        (index (unless (and (plusp (length query)) (find (char query 0) ":@#")) (record-index all))))
    (remove-if-not
     (lambda (note)
       (cond ((equal query ":topics") (topic-p note))
             ((equal query ":dev") (development-links note))
             ((uiop:string-prefix-p ":dev/" query)
              (some (lambda (entry) (under-path (subseq query 1) (first entry)))
                    (development-links note)))
             ((uiop:string-prefix-p ":topic/" query)
              (or (and (topic-p note) (equal (subseq query 1) (topic-key note)))
                  (property note (subseq query 1))))
             ((equal query ":orphans") (not (member (id note) linked)))
             ((equal query ":journal") (property note "journal"))
             ((equal query ":favorites") (property note "favorite"))
             ((equal query ":pinned") (property note "pin"))
             ((equal query ":templates") (property note "template"))
             ((uiop:string-prefix-p ":links/" query)
              (member (parse-integer query :start 7) (targets note all)))
             ((uiop:string-prefix-p "@" query)
              (under-path (subseq query 1) (property note "collection")))
             ((uiop:string-prefix-p "#" query)
              (some (lambda (tag) (under-path (string-left-trim "#" query) (string-left-trim "#" tag)))
                    (cl-ppcre:split "[ ,]+" (or (property note "tags") ""))))
             (t (or (search query (title note) :test #'char-equal)
                    (search query (source note) :test #'char-equal)
                    (and index (matches-crm note query index))))))
     all)))

(defun search-notes (notes query &optional index)
  (cond ((equal query "") notes)
        ((find (char query 0) "#@") (library-filter notes query))
        (t (let ((by-id (or index (record-index notes))))
             (loop for n in notes
                   when (or (matches-crm n query by-id)
                            (some (lambda (s) (and s (search query s :test #'char-equal)))
                                  (list (title n) (source n) (property n "tags") (property n "collection"))))
                     collect n)))))

(defun visit-path (book) (format nil "~A.recent" (notebook-path book)))

(defun visits (book)
  (when (probe-file (visit-path book)) (yason:parse (read-private book (visit-path book)))))

(defun remember-visit (book note)
  (let* ((path (visit-path book)) (ids (cons (id note) (remove (id note) (visits book)))))
    (write-private book path (json (subseq ids 0 (min 40 (length ids)))))))

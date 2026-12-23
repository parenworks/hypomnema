(in-package #:hypomnema)

(defun toggle-flag (book note flag)
  (update-properties book note (list flag (unless (property note flag) "yes"))))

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
  (let ((linked (when (equal query ":orphans")
                  (loop for n in all append (remove (id n) (targets n all))))))
    (remove-if-not
     (lambda (note)
       (cond ((equal query ":orphans") (not (member (id note) linked)))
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
                    (search query (source note) :test #'char-equal)))))
     all)))

(defun visit-path (book) (format nil "~A.recent" (notebook-path book)))

(defun visits (book)
  (when (probe-file (visit-path book)) (yason:parse (read-private book (visit-path book)))))

(defun remember-visit (book note)
  (let* ((path (visit-path book)) (ids (cons (id note) (remove (id note) (visits book)))))
    (write-private book path (json (subseq ids 0 (min 40 (length ids)))))))

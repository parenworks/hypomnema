(defpackage #:hypomnema.desktop
  (:use #:cl #:hypomnema)
  (:local-nicknames (#:ext #:hypomnema.extensions))
  (:export #:serve))

(in-package #:hypomnema.desktop)

(defun object (&rest fields)
  (let ((result (make-hash-table :test #'equal)))
    (loop for (key value) on fields by #'cddr do (setf (gethash key result) value))
    result))

(defun wiki-target (url notes)
  (cond ((cl-ppcre:scan "^hypo:[1-9][0-9]*(#[0-9]+)?\\z" url)
         (find (parse-integer url :start 5 :end (position #\# url)) notes :key #'id))
        ((not (find #\: url))
         (let ((matches (remove-if-not (lambda (n) (string-equal url (title n))) notes)))
           (when (= 1 (length matches)) (first matches))))))

(defun run-data (run text notes)
  (let* ((raw (subseq text (run-start run) (run-end run)))
         (link (and notes (eq :plain (run-kind run)) (uiop:string-prefix-p "[[" raw)
                    (first (organon:parse-inline raw))))
         (url (and (organon:inline-link-p link) (organon:inline-link-url link)))
         (target (and url (wiki-target url notes))))
    (if target
        (object "kind" "wiki" "target" (id target) "url" (title target)
                "anchor" (let ((hash (and (uiop:string-prefix-p "hypo:" url) (position #\# url))))
                           (if hash (parse-integer url :start (1+ hash)) 0))
                "destination" url "spelling" raw
                "text" (if (equal url (organon:inline-link-description link))
                           (title target) (organon:inline-link-description link)))
        (object "kind" (string-downcase (run-kind run)) "text" (run-text run)
                "spelling" raw "url" (or (run-url run) "")))))

(defun styled-runs (block runs text notes &optional (marks ""))
  ;; Organon returns the contents of an emphasis span as text. Reuse its
  ;; parser inside distinct emphasis markers, never inside links or code.
  (loop for run in runs
        for kind = (run-kind run)
        for inside = (run-text run)
        for marker = (case kind (:bold #\*) (:italic #\/) (:strike #\+))
        if (and marker (not (find marker marks)) (plusp (length inside)))
          append (styled-runs block (inline-runs block inside) inside nil
                              (concatenate 'string marks (string marker)))
        else collect
          (let ((data (run-data run text notes)))
            (when (plusp (length marks))
              (setf (gethash "marks" data) marks)
              ;; Avoid introducing links or duplicate delimiters merely
              ;; because text inside a styled span looks like another run.
              (unless (eq kind :code)
                (setf (gethash "kind" data) "plain"
                      (gethash "text" data) (gethash "spelling" data))))
            data)))

(defun block-data (block &optional notes)
  (let* ((text (block-content block)) (runs (inline-runs block text))
         (data (object "id" (id block) "kind" "plain" "text" text
                       "prefix" (subseq (source block) 0 (- (length (source block)) (length text))))))
    (when (or (and notes (not (typep block 'hypomnema::literal-block)) (search "[[" text))
              (some (lambda (run) (not (eq (run-kind run) :plain))) runs))
      (setf (gethash "runs" data) (coerce (styled-runs block runs text notes) 'vector)))
    (typecase block
      (hypomnema::literal-block (setf (gethash "literal" data) 1))
      (heading (setf (gethash "kind" data) "heading" (gethash "depth" data) (depth block)))
      (check-item (setf (gethash "kind" data) "check"
                        (gethash "checked" data) (if (checked-p block) 1 0))))
    data))

(defun presentation-blocks (blocks notes)
  ;; Keep every source line and ID for editing. Only decorate a literal
  ;; region once its matching end is known, including for unknown blocks.
  (let ((rows (map 'vector (lambda (b) (block-data b notes)) blocks))
        (begin nil) (kind nil) (end nil))
    (loop for row across rows for i from 0
          for line = (string-trim '(#\Space #\Tab #\Return) (gethash "text" row))
          do (cond
               (begin
                (when (string-equal line end)
                  (when (member kind '("quote" "src") :test #'equal)
                    (loop for j from begin to i do (setf (gethash "region" (aref rows j)) kind))
                    (setf (gethash "edge" (aref rows begin)) "open"
                          (gethash "edge" row) "close"))
                  (setf begin nil)))
               ((gethash "literal" row)
                (cl-ppcre:register-groups-bind (name language)
                    ("(?i)^#\\+begin_([a-z0-9_-]+)(?:\\s+([a-z0-9_+.-]+))?" line)
                  (setf kind (string-downcase name) begin i end (concatenate 'string "#+end_" kind))
                  (when (and (equal kind "src") language)
                    (setf (gethash "language" row) language))))
               ((and (equal (gethash "kind" row) "plain") (cl-ppcre:scan "^-{5,}$" line))
                (setf (gethash "rule" row) 1))))
    rows))

(defun summary (note)
  (multiple-value-bind (done total) (progress note)
    (let* ((line (find-if (lambda (block) (plusp (length (source block)))) (blocks note)))
           (preview (if line (block-content line) "")))
      (object "id" (id note) "revision" (revision note) "title" (title note)
              "topic" (if (topic-p note) 1 0)
              "preview" (subseq preview 0 (min 160 (length preview)))
              "done" done "total" total "date" (or (scheduled note) "")
              "time" (or (hypomnema::event-range note) "")
              "collection" (or (property note "collection") "")
              "favorite" (if (property note "favorite") 1 0)
              "pin" (if (property note "pin") 1 0)))))

(defun brief (note)
  (object "id" (id note) "revision" (revision note) "title" (title note)))

(defun writing-stats (blocks)
  (let ((words (hypomnema::block-word-count blocks)))
    (object "words" words "minutes" (ceiling words 200)
            "characters" (+ (max 0 (1- (length blocks)))
                            (loop for block in blocks
                                  for text = (source block)
                                  sum (- (length text) (count #\Return text)))))))

(defun detail (note notes)
  (let ((data (summary note)))
    (setf (gethash "source" data) (source note)
          (gethash "stats" data) (writing-stats (blocks note))
          (gethash "topics" data) (map 'vector #'id (remove-if-not (lambda (p) (in-topic-p note p)) (topics notes)))
          (gethash "members" data) (map 'vector #'brief (when (topic-p note) (topic-members notes note)))
          (gethash "tags" data) (or (property note "tags") "")
          (gethash "blocks" data) (presentation-blocks (blocks note) notes))
    data))

(defun link-excerpt (block run)
  (let* ((text (block-content block))
         (spelling (gethash "spelling" run))
         (at (search spelling text))
         (after (+ at (length spelling)))
         (left (max 0 (- at 80)))
         (right (min (length text) (+ after 80)))
         (label (gethash "text" run)))
    (object "context" (concatenate 'string (if (plusp left) "..." "") (subseq text left at)
                                   (subseq label 0 (min 80 (length label)))
                                   (subseq text after right) (if (< right (length text)) "..." ""))
            "block" (id block))))

(defun mention (note name)
  ;; Only count prose, never a destination, code example or part of a word.
  (flet ((word-at (s i)
           (and (<= 0 i) (< i (length s)) (or (alphanumericp (char s i)) (char= #\_ (char s i))))))
    (dolist (block (blocks note))
      (let ((line (block-content block)))
        (when (and (not (typep block 'hypomnema::literal-block))
                   (search name line :test #'char-equal))
          (dolist (run (inline-runs block))
            (let ((s (run-text run)))
              (when (and (eq (run-kind run) :plain) (not (uiop:string-prefix-p "[[" s)))
                (loop for start = 0 then (1+ at)
                      for at = (search name s :test #'char-equal :start2 start)
                      while at
                      unless (or (word-at s (1- at)) (word-at s (+ at (length name))))
                        do (let ((row (brief note)) (pos (+ at (run-start run))))
                             (setf (gethash "block" row) (id block)
                                   (gethash "context" row)
                                   (subseq line (max 0 (- pos 65)) (min (length line) (+ pos 125))))
                             (return-from mention row)))))))))))

(defun neighbourhood (root notes graph-p)
  ;; Index both directions once. Resolve the very same links as the reader,
  ;; excluding literal blocks, ambiguous titles and external addresses.
  (let ((out (make-hash-table)) (in (make-hash-table)) (context (make-hash-table))
        (pages (topics notes)) (memberships (make-hash-table)))
    (flet ((connect (from to)
             (pushnew to (gethash (id from) out))
             (pushnew from (gethash (id to) in))))
      (dolist (note notes)
        (dolist (block (blocks note))
          (when (and (not (typep block 'hypomnema::literal-block)) (search "[[" (source block)))
            (loop for run across (gethash "runs" (block-data block notes) #())
                  for key = (gethash "target" run)
                  when key do
                    (connect note (find key notes :key #'id))
                    (when (and (= key (id root)) (not (gethash (id note) context)))
                      (setf (gethash (id note) context) (link-excerpt block run))))))
        (dolist (page pages)
          (when (in-topic-p note page)
            (connect note page)
            (push (id page) (gethash (id note) memberships))))))
    (labels ((entry (note)
               (let ((data (brief note)))
                 (when graph-p
                   (setf (gethash "topics" data) (coerce (gethash (id note) memberships) 'vector)
                         (gethash "topic" data) (if (topic-p note) 1 0)))
                 data))
             (backlink (note)
               (let ((data (entry note)) (excerpt (gethash (id note) context)))
                 (if excerpt
                     (maphash (lambda (k v) (setf (gethash k data) v)) excerpt)
                     (setf (gethash "membership" data) 1))
                 data)))
      (let ((result (object "id" (id root) "graph" (if graph-p 1 0)
                            "references" (map 'vector (lambda (r) (object "title" (run-text r) "url" (run-url r)))
                                              (web-links root))
                            "outgoing" (map 'vector #'entry (reverse (gethash (id root) out)))
                            "backlinks" (map 'vector #'backlink (reverse (gethash (id root) in))))))
        (unless graph-p
          (setf (gethash "mentions" result)
                (coerce (loop for note in notes
                              unless (or (eq note root) (member root (gethash (id note) out)))
                                append (let ((row (mention note (title root)))) (when row (list row))))
                        'vector)))
        (when graph-p
          ;; Record one shortest path to each neighbour. A path may change
          ;; direction, for example two papers belonging to the same topic.
          (let ((seen (make-hash-table)) (layer (list (cons root nil))) (paths nil))
            (setf (gethash (id root) seen) t)
            (block walk
              (loop for depth from 1 to 3 while layer
                    do (let (next)
                         (loop for (parent . path) in layer do
                           (dolist (edges (list out in))
                             (dolist (note (gethash (id parent) edges))
                               (unless (gethash (id note) seen)
                                 (when (> (hash-table-count seen) 250)
                                   (setf (gethash "limited" result) 1)
                                   (return-from walk))
                                 (let* ((data (entry note))
                                        (steps (cons (object "id" (id parent) "title" (title parent)
                                                             "out" (if (eq edges out) 1 0)) path)))
                                   (setf (gethash (id note) seen) t
                                         (gethash "steps" data) (coerce (reverse steps) 'vector))
                                   (push data paths)
                                   (push (cons note steps) next))))))
                         (setf layer (nreverse next)))))
            (setf (gethash "paths" result) (coerce (nreverse paths) 'vector)
                  (gethash "edges" result)
                  (coerce (loop for note in notes when (gethash (id note) seen)
                                append (loop for target in (gethash (id note) out)
                                             when (and (not (eq target note)) (gethash (id target) seen))
                                               collect (vector (id note) (id target)))) 'vector))))
        result))))

(defun inspector (book notes request)
  (let ((note (find (gethash "id" request) notes :key #'id)))
    (unless note (error 'stale-edit))
    (let ((op (gethash "op" request)))
      (cond ((equal op "split") (detail note notes))
            ((equal op "timeline")
             (object "id" (id note) "timeline" (map 'vector #'brief (history book (id note)))))
            ((equal op "past")
             (let* ((basis (gethash "basis" request))
                    (past (find-note book (id note) :basis basis)))
               (unless (= (revision past) basis) (error 'stale-edit))
               (object "title" (format nil "b~D  ~A" basis (title past)) "past" 1 "id" (id past)
                       "blocks" (map 'vector (lambda (b) (object "text" (source b))) (blocks past)))))
            (t (neighbourhood note notes (equal op "graph")))))))

(defun view-key (view) (concatenate 'string "view/" (ext:identifier view)))

(defun sections (notes)
  (let ((folders (remove-duplicates
                  (loop for n in notes for path = (property n "collection") when path collect path)
                  :test #'string-equal)))
    (append
     (list (cons "all" (stable-sort (copy-list notes)
                                    (lambda (a b) (and (property a "pin") (not (property b "pin"))))))
           (cons "today" (day-events notes (today)))
           (cons "agenda" (hypomnema::scheduled-events notes))
           (cons "lists" (loop for n in notes when (plusp (nth-value 1 (progress n))) collect n))
           (cons "favorites" (library-filter notes ":favorites"))
           (cons "journal" (library-filter notes ":journal")))
     (loop for page in (topics notes)
           collect (cons (topic-key page) (cons page (topic-members notes page))))
     (loop for view in (ext:views)
           collect (cons (view-key view) (ignore-errors (ext:invoke view notes))))
     (loop for path in (sort folders #'string-lessp) for key = (concatenate 'string "@" path)
           collect (cons key (library-filter notes key))))))

(defun workspace (notes request)
  (let* ((groups (sections notes))
         (group (or (assoc (gethash "section" request) groups :test #'equal) (first groups)))
         (query (gethash "query" request ""))
         (matches (if (equal query "") (cdr group)
                      (loop for n in (cdr group)
                            when (some (lambda (s) (and s (search query s :test #'char-equal)))
                                       (list (title n) (source n) (property n "tags") (property n "collection")))
                              collect n)))
         (selected (or (find (gethash "id" request) matches :key #'id) (first matches))))
    (object "section" (car group) "query" query
            "sections" (map 'vector (lambda (g)
                                      (let ((topic (uiop:string-prefix-p "topic/" (car g)))
                                            (view (find (car g) (ext:views) :key #'view-key :test #'equal)))
                                        (object "key" (car g) "label" (cond (view (ext:label view)) (topic (title (second g))) (t ""))
                                                "count" (- (length (cdr g)) (if topic 1 0))))) groups)
            "commands" (map 'vector (lambda (cmd) (object "key" (ext:identifier cmd) "title" (ext:label cmd))) (ext:commands))
            "library" (map 'vector #'brief notes)
            "topics" (map 'vector #'brief (topics notes))
            "notes" (map 'vector #'summary matches)
            "note" (if selected (detail selected notes) (object)))))

(defun appointment (note day)
  (let ((time (property note "time")) (duration (hypomnema::event-duration note)))
    (object "id" (id note) "revision" (revision note) "title" (title note)
            "date" (scheduled note) "occurrence" day
            "time" (or time "") "range" (or (hypomnema::event-range note) "")
            "duration" (if (and duration time) (princ-to-string duration) "")
            "lead" (or (property note "reminder") "") "repeat" (or (property note "repeat") "")
            "deadline" (or (property note "deadline") "") "calendar" (or (property note "calendar") "")
            "colour" (or (property note "colour") "mint")
            "done" (if (hypomnema::completed-on-p note day) 1 0)
            "due" (if (hypomnema::scheduled-on-p note day) 0 1))))

(defun arrange-week-day (events)
  ;; DAY-EVENTS already sorts by start. Reuse a lane once its last card
  ;; ends, and give a connected set of overlapping cards the same width.
  (let ((lanes (make-array 0 :adjustable t :fill-pointer 0)) group (until 0))
    (flet ((finish-group ()
             (dolist (card group) (setf (gethash "lanes" card) (length lanes)))
             (setf group nil (fill-pointer lanes) 0)))
      (loop for card across events for time = (gethash "time" card)
            when (and (plusp (length time)) (zerop (gethash "due" card))) do
              (let* ((start (+ (* 60 (parse-integer time :end 2)) (parse-integer time :start 3)))
                     (duration (gethash "duration" card))
                     ;; Minimum hit area and default height are visual, never saved.
                     (end (+ start (max 22 (if (equal duration "") 45 (parse-integer duration))))))
                (when (>= start until) (finish-group))
                (let ((lane (or (position-if (lambda (last) (<= last start)) lanes)
                                (vector-push-extend 0 lanes))))
                  (setf (aref lanes lane) end
                        (gethash "lane" card) lane
                        (gethash "start" card) start
                        (gethash "end" card) (min end 1440)
                        until (max end until))
                  (push card group))))
      (finish-group)))
  events)

(defun calendar-data (notes request)
  (let* ((day (gethash "date" request))
         (week (equal (gethash "period" request) "week"))
         (base (if week day (concatenate 'string (subseq day 0 8) "01")))
         (monday (shift-day base (- (weekday base)))))
    (object "days"
            (coerce (loop for i below (if week 7 42) for stamp = (shift-day monday i)
                          for events = (if (= 10 (length stamp))
                                           (map 'vector (lambda (n) (appointment n stamp)) (day-events notes stamp))
                                           #())
                          collect (object "date" stamp "events" (if week (arrange-week-day events) events)))
                    'vector))))

(defun schedule (book notes request)
  (flet ((field (key) (gethash key request "")))
    (let* ((key (gethash "id" request))
           (note (unless (zerop key) (find key notes :key #'id)))
           (options (loop for n in notes for name = (property n "calendar")
                          when name collect (cons name (property n "colour")))))
      (unless (or (zerop key) (and note (= (revision note) (field "revision")))) (error 'stale-edit))
      (multiple-value-bind (spec extras)
          (hypomnema::schedule-fields note options (field "date") (field "time") (field "repeat")
                                      (field "deadline") (field "lead") (field "duration")
                                      (field "calendar") (field "colour"))
        (if note (set-plan book note spec extras (field "title"))
            (multiple-value-bind (day fields) (hypomnema::parse-plan spec)
              (unless day (error "Choose a date."))
              (create-note book (field "title") :scheduled day :fields (append fields extras))))))))

(defun mutate (book notes request op)
  (flet ((arg (name) (gethash name request)))
    (cond ((equal op "create") (create-note book (arg "title") :text (arg "source")
                                            :fields (topic-fields (topic-for notes (arg "section")))))
          ((equal op "topic") (ensure-topic book (arg "name")))
          ((equal op "event") (schedule book notes request))
          ((equal op "extension")
           (let ((note (find (arg "id") notes :key #'id)))
             (when (and note (/= (revision note) (arg "revision"))) (error 'stale-edit))
             (ext:invoke (ext:find-command (arg "name")) book note)))
          ((equal op "journal") (daily-note book))
          (t
           (let ((note (find (arg "id") notes :key #'id)))
             ;; The UI's snapshot may predate our cache. The writer separately
             ;; checks the persisted revision inside the transaction.
             (unless (and note (eql (revision note) (arg "revision"))) (error 'stale-edit))
             (cond ((equal op "save") (hypomnema::save-ordered-source
                                       book note (arg "title") (arg "source") (arg "rowIds")))
                   ((equal op "move") (hypomnema::move-event book note (arg "date")
                                         (or (arg "time") (property note "time"))))
                   ((equal op "occurrence") (hypomnema::toggle-occurrence book note (arg "occurrence")))
                   ((equal op "membership")
                    (let* ((other (find (arg "target") notes :key #'id))
                           (member (if (topic-p note) other note))
                           (page (if (topic-p note) note other)))
                      (unless (and other (= (revision other) (arg "targetRevision"))) (error 'stale-edit))
                      (set-topic book member page (not (in-topic-p member page)))))
                   ((equal op "check")
                    (toggle-item book note (find (arg "block") (blocks note) :key #'id)))
                   ((member op '("favorite" "pin") :test #'equal) (toggle-flag book note op))
                   (t (error "Unknown operation."))))))))

(defun draft-blocks (source)
  (hypomnema::classify-lines
   (loop for text in (hypomnema::lines source) for i from 1 collect (list (- i) text))))

(defun preview (request notes)
  (let* ((blocks (draft-blocks (gethash "source" request)))
         (items (remove-if-not (lambda (b) (typep b 'check-item)) blocks)))
    (object "title" (gethash "title" request) "id" -1
            "stats" (writing-stats blocks)
            "done" (count-if #'checked-p items) "total" (length items)
            "blocks" (presentation-blocks blocks notes))))

(defun call-with-draft (book function &optional primary)
  ;; Only the main editor claims abandoned drafts. A second slot must not
  ;; reuse its sibling's lock even on systems with process-scoped locks.
  (flet ((path (n) (format nil "~A.desktop-~D.draft" (notebook-path book) n))
         (lock (path) (concatenate 'string path ".lock")))
    (loop for recover in (if primary '(nil) '(t nil)) do
      (loop for n from 0 for file = (path n) for guard = (lock file)
            until (and recover (not (probe-file guard)))
            when (and (not (equal file primary))
                      (if primary (not (probe-file file)) (or (not recover) (probe-file file)))) do
              (with-open-file (stream guard :direction :output :if-exists :append :if-does-not-exist :create)
                (when (and (zerop (hypomnema::file-lock (sb-sys:fd-stream-fd stream) 6))
                           (or (not primary) (not (probe-file file))))
                  (return-from call-with-draft (funcall function file))))))))

(defun checkpoint (book draft request)
  (handler-case
      (let ((text (gethash "source" request)))
        (if text
            (write-private book draft (json request))
            (uiop:delete-file-if-exists draft))
        ;; Reuse the checkpoint snapshot without making typing wait for a
        ;; preview. A failed count must not turn a saved draft into an error.
        (object "checkpoint" "ok" "stats" (when text (ignore-errors (writing-stats (draft-blocks text))))))
    (error () (object "checkpoint" "failed"))))

(defun transfer-org (notes request importing)
  (let* ((name (coerce (gethash "path" request) 'simple-string))
         (path (uiop:parse-native-namestring name)))
    (unless (and (uiop:absolute-pathname-p path) (not (wild-pathname-p path)))
      (error "Choose a local path."))
    (if importing
        (progn
          (unless (sb-posix:s-isreg (sb-posix:stat-mode (sb-posix:stat name)))
            (error "Choose a regular file."))
          (object "name" (pathname-name path)
                  "import" (babel:octets-to-string (hypomnema::file-bytes path (* 4 1024 1024))
                                                   :encoding :utf-8 :errorp t)))
        (let ((note (find (gethash "id" request) notes :key #'id)))
          (unless (and note (= (revision note) (gethash "revision" request))) (error 'stale-edit))
          (hypomnema::write-new-bytes path (babel:string-to-octets (source note) :encoding :utf-8))
          (object "exported" 1)))))

(defun refresh-snapshot (book)
  ;; Each reader briefly needs the local writer lock to replay the notebook.
  ;; Only this read is safe to retry when several windows launch together.
  (loop for attempt from 0
        do (handler-case (return (documents book))
             (kairos/storage/wal::writer-busy (condition)
               (when (= attempt 6) (error condition))
               (sleep (* 0.015 (1+ attempt)))))))

(defun serve-window (book draft split-draft)
  ;; One private child per window. Only JSON records go to the parent pipe.
  (let ((out *standard-output*) (*standard-output* *error-output*) notes (initial t))
    (flet ((dispatch (request)
             (let ((op (gethash "op" request)))
               (cond ((equal op "checkpoint") (return-from dispatch (checkpoint book draft request)))
                     ((equal op "split-checkpoint")
                      (let ((reply (checkpoint book split-draft request)))
                        (setf (gethash "split" reply) 1)
                        (return-from dispatch reply)))
                     ((member op '("split-save" "split-copy") :test #'equal)
                      (let ((saved (mutate book notes request (if (equal op "split-copy") "create" "save"))))
                        (setf notes (cons saved (remove (id saved) notes :key #'id)))
                        (return-from dispatch (object "splitSaved" (detail saved notes)))))
                     ((member op '("import-org" "export-org") :test #'equal)
                      (return-from dispatch (transfer-org notes request (equal op "import-org"))))
                     ((equal op "calendar") (return-from dispatch (object "calendar" (calendar-data notes request))))
                     ((member op '("split" "connections" "graph" "timeline" "past") :test #'equal)
                      (return-from dispatch (object "panel" (inspector book notes request))))
                     ((member op '("preview" "split-preview") :test #'equal)
                      (return-from dispatch (object "preview" (preview request notes))))
                     ((equal op "refresh") (setf notes (refresh-snapshot book)))
                     ((equal op "browse"))
                     (t
                      (let ((saved (mutate book notes request op)))
                        (setf notes (cons saved (remove (id saved) notes :key #'id)))
                        (unless (equal op "membership") (setf (gethash "id" request) (id saved)))
                        (when (member op '("extension" "journal") :test #'equal)
                          (setf (gethash "section" request) "all"))
                        (when (member op '("save" "create" "topic" "journal" "extension") :test #'equal)
                          (setf (gethash "query" request) ""
                                (gethash "section" request)
                                (cond ((topic-p saved) (topic-key saved))
                                      ((topic-for notes (gethash "section" request)) (gethash "section" request))
                                      (t "all")))))))
               (let ((data (workspace notes request)))
                 (setf (gethash "path" data) (namestring (notebook-path book)))
                 (when initial
                   (when (probe-file draft)
                     (setf (gethash "recovery" data) (yason:parse (read-private book draft))))
                   (setf initial nil))
                 data))))
      (loop for line = (read-line *standard-input* nil) while line do
        (write-line (handler-case (json (dispatch (yason:parse line)))
                      (stale-edit () (json (object "error" "stale")))
                      (error () (json (object "error" "notebook"))))
                    out)
        (finish-output out)))))

(defun serve (book)
  (ext:load-extensions)
  (call-with-draft book
    (lambda (draft)
      (call-with-draft book (lambda (second) (serve-window book draft second)) draft))))

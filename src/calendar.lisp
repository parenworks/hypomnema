(in-package #:hypomnema)

(defun day-time (day)
  (valid-date day)
  (when (string< day "1900-01-01") (error "Calendar starts in 1900."))
  (encode-universal-time 0 0 12 (parse-integer day :start 8)
                         (parse-integer day :start 5 :end 7) (parse-integer day :end 4) 0))

(defun iso-date (stamp &optional zone)
  (multiple-value-bind (s m h d month y) (decode-universal-time stamp zone)
    (declare (ignore s m h))
    (format nil "~4,'0D-~2,'0D-~2,'0D" y month d)))

(defun shift-day (day n)
  (iso-date (+ (day-time day) (* n 86400)) 0))

(defun weekday (day) (nth-value 6 (decode-universal-time (day-time day) 0)))

(defun scheduled-on-p (note day)
  (let ((start (scheduled note)))
    (and start (string<= start day)
             (let ((rule (property note "repeat")))
               (cond ((equal day start) t)
                     ((equal rule "daily") t)
                     ((equal rule "weekly") (= (weekday start) (weekday day)))
                     ((equal rule "monthly") (string= start day :start1 8 :start2 8))
                     ((equal rule "yearly") (string= start day :start1 5 :start2 5)))))))

(defun occurs-p (note day)
  (or (equal day (property note "deadline")) (scheduled-on-p note day)))

(defun completed-on-p (note day)
  (property note (concatenate 'string "done/" day)))

(defun toggle-occurrence (book note day)
  (valid-date day)
  (unless (occurs-p note day) (error "Nothing scheduled on ~A." day))
  (toggle-flag book note (concatenate 'string "done/" day)))

(defun event-time (note day)
  (if (scheduled-on-p note day) (or (property note "time") "") "23:59"))

(defun day-events (notes day)
  (valid-date day)
  ;; STABLE-SORT is destructive; REMOVE-IF-NOT may share the snapshot's tail.
  (stable-sort (loop for n in notes when (occurs-p n day) collect n)
               #'string< :key (lambda (n) (event-time n day))))

(defun scheduled-events (notes)
  (stable-sort (loop for n in notes when (scheduled n) collect n) #'string<
               :key (lambda (n) (concatenate 'string (scheduled n) (or (property n "time") "")))))

(defmethod agenda ((book notebook) &key day)
  (if day (day-events (documents book) day) (scheduled-events (documents book))))

(defun plan-text (note)
  (if (scheduled note)
      (format nil "~A~@[ ~A~]~@[ ~A~]~@[ !~A~]~@[ ~~~A~]"
              (scheduled note) (property note "time") (property note "repeat")
              (property note "deadline") (property note "reminder"))
      ""))

(defun clock-p (text)
  (cl-ppcre:scan "^([01][0-9]|2[0-3]):[0-5][0-9]\\z" text))

;; Floating iCalendar times use a uniform wall clock, even across DST changes.
(defun wall-time (date clock)
  (+ (- (day-time date) 43200)
     (if clock (+ (* 3600 (parse-integer clock :end 2))
                  (* 60 (parse-integer clock :start 3))) 0)))

(defun end-time (end)
  (let ((date (format nil "~A-~A-~A" (subseq end 0 4) (subseq end 4 6) (subseq end 6 8)))
        (clock (when (> (length end) 8)
                 (format nil "~A:~A" (subseq end 9 11) (subseq end 11 13)))))
    (when (and clock (not (clock-p clock))) (error "Invalid event end time."))
    (wall-time date clock)))

(defun event-duration (note)
  (let ((end (property note "end")))
    (when (and end (scheduled note))
      (truncate (- (end-time end) (wall-time (scheduled note) (property note "time"))) 60))))

(defun event-end (date clock minutes)
  (when minutes
    (unless (and (integerp minutes) (plusp minutes) (or clock (zerop (mod minutes 1440))))
      (error "Invalid event duration."))
    (let* ((stamp (+ (wall-time date clock) (* minutes 60)))
           (day (iso-date stamp 0)))
      (valid-date day)
      (multiple-value-bind (sec min hour) (decode-universal-time stamp 0)
        (declare (ignore sec))
        (format nil "~A~@[T~2,'0D~2,'0D00~]" (remove #\- day) (and clock hour) min)))))

(defun event-range (note)
  (let ((time (property note "time")) (end (property note "end")))
    (if (and time end)
        (let ((days (floor (- (end-time end) (wall-time (scheduled note) nil)) 86400)))
          (format nil "~A-~A:~A~@[ +~Dd~]" time (subseq end 9 11) (subseq end 11 13)
                  (when (plusp days) days)))
        time)))

(defun reminder-minutes-p (text)
  (and (cl-ppcre:scan "^[0-9]{1,5}\\z" text) (<= (parse-integer text) 10080)))

(defun parse-plan (spec)
  (let* ((parts (remove "" (cl-ppcre:split "\\s+" spec) :test #'equal))
         (date (pop parts)) time repeat deadline reminder)
    (when date (day-time date))
    (dolist (part parts)
      (cond ((and (not time) (clock-p part))
             (setf time part))
            ((and (not repeat) (member part '("daily" "weekly" "monthly" "yearly") :test #'equal))
             (setf repeat part))
            ((and (not deadline) (char= #\! (char part 0)))
             (setf deadline (valid-date (subseq part 1)))
             (when (string< deadline date) (error "Deadline precedes start.")))
            ((and (not reminder) (char= #\~ (char part 0)))
             (setf reminder (subseq part 1))
             (unless (reminder-minutes-p reminder) (error "Use 0 to 10080 reminder minutes.")))
            (t (error "Use YYYY-MM-DD [HH:MM] [weekly] [!deadline] [~~minutes]."))))
    (values date (list (list "time" time) (list "repeat" repeat)
                       (list "deadline" deadline) (list "reminder" reminder)))))

(defparameter *calendar-colours* '("mint" "blue" "amber" "rose" "lilac" "sky"))

(defun calendar-colour (note)
  (let ((colour (property note "colour")))
    (if (member colour *calendar-colours* :test #'equal) colour "mint")))

(defun named-calendars (notes)
  ;; Documents are newest first. Retain the most recent spelling and colour.
  (let (options)
    (dolist (note notes)
      (let ((name (property note "calendar")))
        (when (and name (not (assoc name options :test #'string-equal)))
          (push (cons name (calendar-colour note)) options))))
    (sort options #'string-lessp :key #'car)))

(defun calendar-notes (notes filter)
  "NIL shows all calendars. An empty string selects unassigned entries."
  (if filter
      (loop for n in notes when (string-equal filter (or (property n "calendar") "")) collect n)
      notes))

(defun schedule-fields (note options day time repeat deadline lead duration name colour)
  (unless (and (or (equal day "") (day-time day))
               (or (equal time "") (clock-p time))
               (or (equal duration "")
                   (and (plusp (length time)) (cl-ppcre:scan "^[1-9][0-9]{0,9}\\z" duration)))
               (member colour *calendar-colours* :test #'equal)
               (member repeat '("" "daily" "weekly" "monthly" "yearly") :test #'equal)
               (or (equal lead "") (reminder-minutes-p lead))
               (or (equal deadline "") (day-time deadline))
               (or (plusp (length day)) (every (lambda (s) (equal s "")) (list time repeat deadline lead))))
    (error "Invalid schedule."))
  (let* ((existing (assoc name options :test #'string-equal))
         (calendar (unless (equal name "") (or (car existing) (single-line name))))
         (end (cond ((plusp (length duration)) (event-end day time (parse-integer duration)))
                    ((and note (plusp (length day)) (equal time "") (not (property note "time")))
                     (event-end day nil (event-duration note))))))
    (values (format nil "~A ~A ~A~@[ !~A~]~@[ ~~~A~]" day time repeat
                    (unless (equal deadline "") deadline) (unless (equal lead "") lead))
            (list (list "end" end) (list "calendar" calendar)
                  (list "colour" (and calendar (or (cdr existing) colour)))))))

(defun set-plan (book note spec &optional extras title)
  (when title (single-line title))
  (multiple-value-bind (day fields) (parse-plan spec)
    (let ((clock (second (assoc "time" fields :test #'equal))))
      (unless (assoc "end" extras :test #'equal)
        (push (list "end" (when (and day (eq (null clock) (null (property note "time"))))
                            (event-end day clock (event-duration note)))) fields)))
    (unless (equal day (scheduled note))
      (loop for (name) in (properties note) when (uiop:string-prefix-p "done/" name)
            do (push (list name nil) fields)))
    (change-note book note
      (lambda (current)
        (append (when (and title (not (equal title (title current))))
                  (list (d:make-datom (id current) :note/title title)))
                (unless (equal day (scheduled current))
                  (list (d:make-datom (id current) :note/day (or day ""))))
                (property-changes (id current) (properties current) (append fields extras)))))))

(defun move-event (book note date clock)
  (day-time date)
  (unless (and (scheduled note) (not (property note "repeat"))
               (not (completed-on-p note (scheduled note)))
               (or (null clock) (clock-p clock)))
    (error "Only unfinished, one-off events can be moved."))
  (when (and (property note "end") (not (eq (null clock) (null (property note "time")))))
    (error "Change timed or all-day duration in Schedule."))
  (set-plan book note
            (format nil "~A~@[ ~A~]~@[ !~A~]~@[ ~~~A~]" date clock
                    (property note "deadline") (property note "reminder"))))

(defmethod schedule-note ((book notebook) (note document) day)
  (set-plan book note (or day "")))

(defun plan-summary (note day)
  (format nil "~A ~A~A  ~A~A" (if (completed-on-p note day) "[X]" "[ ]")
          (event-time note day) (if (equal day (property note "deadline")) " DUE" "")
          (title note) (if (property note "repeat") "  *" "")))

(defun calendar-lines (notes day weekly)
  (let* ((start (if weekly (shift-day day (- (weekday day)))
                    (concatenate 'string (subseq day 0 8) "01")))
         (days #("Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun")))
    (if weekly
        (loop for i below 7 for stamp = (shift-day start i)
              append (cons (format nil "~A ~A  ~A" (if (equal stamp day) ">" " ") (aref days i) stamp)
                           (loop for n in (day-events notes stamp)
                                 collect (format nil "    #~D  ~A" (id n) (plan-summary n stamp)))))
        (append
         (list (subseq start 0 7) " Mon  Tue  Wed  Thu  Fri  Sat  Sun")
         (loop for week below 6 for offset = (- (* 7 week) (weekday start))
               while (or (minusp offset) (string= start (shift-day start offset) :end1 7 :end2 7))
               collect (with-output-to-string (out)
                         (loop for i below 7 for stamp = (shift-day start (+ offset i))
                               for selected = (equal day stamp)
                               do (if (string= stamp start :end1 7 :end2 7)
                                      (format out "~A~A~A~A" (if selected "[" " ") (subseq stamp 8)
                                              (if selected "]" " ") (if (day-events notes stamp) "*" " "))
                                      (write-string "     " out)))))
         (list "" (format nil "~A   /   * Scheduled" day))
         (loop for n in (day-events notes day) collect (format nil "#~D  ~A" (id n) (plan-summary n day)))))))

(defun alarm-time (day clock)
  (encode-universal-time 0 (parse-integer clock :start 3) (parse-integer clock :end 2)
                         (parse-integer day :start 8) (parse-integer day :start 5 :end 7)
                         (parse-integer day :end 4)))

(defun due-reminders (notes now)
  (loop for delta from -1 to 8 for day = (shift-day (iso-date now) delta)
        append (loop for note in (day-events notes day) for minutes = (property note "reminder")
                     for time = (event-time note day)
                     for due = (and minutes (- (alarm-time day (if (equal time "") "09:00" time))
                                               (* 60 (parse-integer minutes))))
                     when (and due (not (completed-on-p note day)) (<= (- now 86400) due now))
                       collect (list (format nil "~D/~D" (id note) due)
                                     (format nil "~A  ~A" day (plan-summary note day))))))

(defun reminders (book &key notify (now (get-universal-time)))
  (let ((path (format nil "~A.reminders" (notebook-path book))))
    (with-local-lock ((format nil "~A.lock" path))
      (let ((seen (when (probe-file path) (yason:parse (read-private book path))))
            (due (due-reminders (documents book) now)))
        (loop for (key text) in due unless (member key seen :test #'equal)
              collect (progn
                        (when notify
                          (funcall notify text)
                          (push key seen)
                          (write-private book path (json seen)))
                        text))))))

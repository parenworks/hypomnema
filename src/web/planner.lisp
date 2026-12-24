(in-package #:hypomnema.web)

(defparameter *months* #("January" "February" "March" "April" "May" "June"
                         "July" "August" "September" "October" "November" "December"))
(defparameter *days* #("Monday" "Tuesday" "Wednesday" "Thursday" "Friday" "Saturday" "Sunday"))

(defun month-name (date)
  (aref *months* (1- (parse-integer date :start 5 :end 7))))

(defun day-number (date)
  (parse-integer date :start 8))

(defun first-of-month (date)
  (concatenate 'string (subseq date 0 8) "01"))

(defun month-days (date)
  (if (string= date "9999-12" :end1 7) 31
      (day-number (shift-day (first-of-month (shift-day (first-of-month date) 31)) -1))))

(defun adjacent-period (date weekly direction)
  (when (and (minusp direction)
             (if weekly (string< date "1900-01-08") (string< date "1900-02-01")))
    (return-from adjacent-period nil))
  (let ((next (if weekly (shift-day date (* direction 7))
                  (shift-day (first-of-month date) (if (plusp direction) 31 -1)))))
    (when (and (= 10 (length next)) (string<= "1900-01-01" next))
      (if weekly next
          (shift-day (first-of-month next) (1- (min (day-number date) (month-days next))))))))

(defun period-label (date weekly)
  (if weekly
      (let* ((start (shift-day date (- (weekday date))))
             (end (shift-day start 6)))
        (when (> (length end) 10) (setf end "9999-12-31"))
        (format nil "~D ~A - ~D ~A ~A" (day-number start) (subseq (month-name start) 0 3)
                (day-number end) (subseq (month-name end) 0 3) (subseq end 0 4)))
      (format nil "~A ~A" (month-name date) (subseq date 0 4))))

(defun calendar-controls (view)
  (let ((date (calendar-date view)) (weekly (view-weekly view)))
    (spinneret:with-html-string
      (:header :class "cal-controls"
       (:div :class "period"
        (:h1 :aria-live "polite" (period-label date weekly))
        (loop for dir in '(-1 1) for icon in '(:prev :next) for name in '("Previous" "Next")
              for target = (adjacent-period date weekly dir) do
          (:button :data-on-click "/act" :data-param-op "date" :data-param-arg target
                   :disabled (null target) :aria-label (format nil "~A ~A" name (if weekly "week" "month"))
            (:raw (icon icon)))))
       (:button :class "go-today" :data-on-click "/act" :data-param-op "date" :data-param-arg (view-day view)
         "Today")
       (:div :class "period-toggle" :role "group" :aria-label "Calendar view"
        (loop for mode in '("month" "week") do
          (:button :data-on-click "/act" :data-param-op "period" :data-param-arg mode
                   :aria-pressed (if (equal mode (if weekly "week" "month")) "true" "false")
            (string-capitalize mode))))
       (:raw (appearance))))))

(defun event-clock (note date)
  (if (hypomnema::scheduled-on-p note date)
      (or (hypomnema::event-range note date) "All day")
      "23:59"))

(defun event-style (note date)
  (cond ((hypomnema::completed-on-p note date) "done")
        ((equal date (property note "deadline")) "due")
        ((property note "repeat") "repeats")
        (t "once")))

(defun calendar-entry (note date &optional detail)
  (let* ((style (event-style note date)) (clock (event-clock note date))
         (start (hypomnema::event-time note date))
         (duration (and (hypomnema::scheduled-on-p note date) (hypomnema::event-duration note)))
         (calendar (property note "calendar"))
         (movable (and (equal date (scheduled note)) (not (property note "repeat"))
                       (not (hypomnema::completed-on-p note date))))
         (label (format nil "~A  ~A~@[ / ~A~]" clock (title note) calendar)))
    (spinneret:with-html-string
      (:button :class (concatenate 'string (if detail "appointment " "cal-entry ") style)
               :data-on-click "/act" :data-param-op "open" :data-param-arg (id note)
               :draggable (when movable "true") :data-revision (revision note)
               :data-start start :data-duration duration
               :data-colour (when calendar (calendar-colour note))
               :data-param-date date :title label :aria-label (unless detail (format nil "~A ~A" date label))
        (:span :class "cal-time" clock)
        (:strong (title note))
        (when detail
          (:small
           (when calendar (:span :class "calendar-name" calendar))
           (when (equal style "done") (:span "Completed"))
           (when (equal date (property note "deadline")) (:span "Deadline"))
           (when (property note "repeat") (:span (string-capitalize (property note "repeat"))))
           (when (and (hypomnema::scheduled-on-p note date) (property note "reminder"))
             (:span (reminder-label (property note "reminder"))))))))))

(defun day-class (view day)
  (format nil "cal-day~:[~; selected~]~:[~; today~]~:[~; outside~]"
          (equal day (calendar-date view)) (equal day (view-day view))
          (and (not (view-weekly view)) (string/= day (calendar-date view) :end1 7 :end2 7))))

(defun date-button (view day events)
  (spinneret:with-html-string
    (:button :class "day-number" :data-on-click "/act" :data-param-op "date" :data-param-arg day
             :aria-pressed (if (equal day (calendar-date view)) "true" "false")
             :aria-label (format nil "~A, ~D event~:P" day (length events))
      (when (view-weekly view) (:small (subseq (aref *days* (weekday day)) 0 3)))
      (:span (day-number day))
      (unless (view-weekly view)
        (:span :class "dots"
         (loop for note in events repeat 3 do
           (:i :class (event-style note day)
               :data-colour (when (property note "calendar") (calendar-colour note)))))))))

(defun month-grid (view)
  (let* ((date (calendar-date view)) (first (first-of-month date))
         (offset (weekday first)) (rows (ceiling (+ offset (month-days date)) 7)))
    (spinneret:with-html-string
      (:div :class "month-grid"
       (loop for name across *days* do (:div :class "weekday" (subseq name 0 3)))
       (loop for i below (* 7 rows) for day = (shift-day first (- i offset))
             for events = (and (= 10 (length day)) (visible-events view day)) do
         (if (/= 10 (length day)) (:div :class "cal-day outside")
             (:div :class (day-class view day) :data-drop-date day
              (:raw (date-button view day events))
              (loop for note in events repeat 2 do (:raw (calendar-entry note day)))
              (when (> (length events) 2)
                (:span :class "extra" (format nil "+~D more" (- (length events) 2)))))))))))

(defun hour-of (note date)
  (let ((clock (hypomnema::event-time note date)))
    (unless (equal clock "") (parse-integer clock :end 2))))

(defun last-hour (note date)
  (let ((duration (and (hypomnema::scheduled-on-p note date) (hypomnema::event-duration note))))
    (if duration
        (min 23 (+ (hour-of note date)
                   (floor (+ (parse-integer (property note "time") :start 3) duration -1) 60)))
        (hour-of note date))))

(defun week-grid (view)
  (let* ((date (calendar-date view)) (start (shift-day date (- (weekday date))))
         (days (loop for i below 7 for day = (shift-day start i)
                     collect (when (= 10 (length day)) day)))
         (events (loop for day in days collect (when day (visible-events view day))))
         ;; Extend the working day to include every early or late appointment.
         (hours (loop for day in days for notes in events append
                  (loop for note in notes for hour = (hour-of note day)
                        when hour append (list hour (last-hour note day))))))
    (spinneret:with-html-string
      (:div :class "week-grid"
       (:div :class "weekday" "Time")
       (loop for day in days for notes in events do
         (if day (:div :class (day-class view day) (:raw (date-button view day notes))) (:div)))
       (dolist (hour (cons nil (loop for h from (reduce #'min hours :initial-value 8)
                                    to (reduce #'max hours :initial-value 18) collect h)))
         (let ((clock (and hour (format nil "~2,'0D:00" hour))))
           (:div :class "hour" (or clock "All day"))
           (loop for day in days for notes in events do
             (:div :class (if (equal day date) "slot selected" "slot")
                   :data-drop-date day :data-drop-time (or clock "")
              (when day
                (:button :class "slot-add" :data-on-click "/act" :data-param-op "slot"
                         :data-param-arg day :data-param-time (or clock "")
                         :aria-label (format nil "New event ~A ~A" day (or clock "all day")))
                (dolist (note notes)
                  (when (eql hour (hour-of note day))
                    (:raw (calendar-entry note day)))))))))))))

(defun calendar-filters (view)
  (let ((options (calendar-options view)) (filter (view-calendar-filter view)))
    (when (or options filter)
      (spinneret:with-html-string
        (:div :class "calendar-filters" :role "group" :aria-label "Show calendar"
         (:button :data-on-click "/act" :data-param-op "filter" :data-param-arg ""
                  :aria-pressed (if filter "false" "true") "All calendars")
         (loop for (name . colour) in options do
           (:button :data-on-click "/act" :data-param-op "filter" :data-param-arg name
                    :data-colour colour :aria-pressed (if (equal name filter) "true" "false")
             (:i) name)))))))

(defun day-agenda (view)
  (let* ((date (calendar-date view)) (events (visible-events view date)))
    (spinneret:with-html-string
      (:section :class "day-agenda" :aria-label "Selected day"
       (:div :class "day-heading"
        (:div :class "eyebrow" (aref *days* (weekday date)))
        (:h2 (format nil "~D ~A" (day-number date) (month-name date)))
        (:button :class "primary" :data-on-click "/act" :data-param-op "event"
          (:raw (icon :plus)) "New event"))
       (:raw (or (calendar-filters view) ""))
       (if events
           (dolist (note events) (:raw (calendar-entry note date t)))
           (:p :class "muted" "No events scheduled."))
       (:label :class "jump-date" "Jump to date"
        (:input :type "date" :id (concatenate 'string "jump-" date)
                :value date :min "1900-01-01" :max "9999-12-31"
                :data-on-change "/act" :data-param-op "date"))))))

(defun calendar-html (view)
  (spinneret:with-html-string
    (:div :class "planner"
     (:form :id "move-event" :hidden t :data-on-submit "/act" :data-form-only "true" :data-param-op "move"
      (dolist (name '("id" "rev" "date" "time")) (:input :type "hidden" :name name)))
     (:raw (calendar-controls view))
     (:div :class "calendar-layout"
      (:div :class "calendar-grid"
       (:raw (if (view-weekly view) (week-grid view) (month-grid view))))
      (:raw (day-agenda view))))))

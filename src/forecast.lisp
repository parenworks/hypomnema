(in-package #:hypomnema)

;; Integer days from Monday 1900-01-01 keep the network independent of DST.
(defun plan-day (date) (floor (day-time date) 86400))
(defun plan-date (day) (iso-date (+ 43200 (* day 86400)) 0))

(defstruct activity row people projects lane duration weekdays holidays
  predecessors successors start finish latest (pending 0) (selected nil))

(defun working-p (task day)
  (and (find (digit-char (1+ (mod day 7))) (activity-weekdays task))
       (not (member day (activity-holidays task)))))

(defun work-boundary (task day step &optional (count 1))
  (loop for d = day then (+ d step)
        when (and (working-p task d) (zerop (decf count))) return d))

(defun working-days (task start end)
  ;; The portfolio may span decades. Count complete weeks in constant time.
  (multiple-value-bind (weeks extra) (floor (- end start) 7)
    (- (+ (* weeks (length (activity-weekdays task)))
          (loop for d from start repeat extra
                count (find (digit-char (1+ (mod d 7))) (activity-weekdays task))))
       (loop for d in (activity-holidays task)
             count (and (<= start d) (< d end)
                        (find (digit-char (1+ (mod d 7))) (activity-weekdays task)))))))

(defun scheduled-activity (item scope day)
  (let* ((row (getf item :row))
         (projects (sort (copy-list (getf item :projects)) #'< :key #'id))
         (starts (loop for project in (cons row projects) for date = (record-value project "start")
                       when date collect (plan-day date)))
         (calendar (or (record-value row "weekdays")
                       (loop for p in projects thereis (record-value p "weekdays")) "12345")))
    (make-activity
     :row row :people (getf item :assignees) :projects projects :lane (getf item :lane)
     :selected (or (null scope) (member scope (getf item :scopes)))
     :start (if starts (reduce #'max starts) day) :weekdays calendar
     :holidays (remove-duplicates
                (loop for project in (cons row projects) for text = (record-value project "holidays")
                      when text append (mapcar #'plan-day (module-words text))))
     :duration (if (equal (getf item :category) "milestone") 0 (or (record-value row "duration") 1)))))

(defun schedule-network (tasks)
  "Schedule all predecessors before filtering. Float is relative to the selected finish."
  (let ((index (make-hash-table)) ready reverse-order finish)
    (dolist (task tasks) (setf (gethash (id (activity-row task)) index) task))
    (dolist (task tasks)
      (loop for key in (prerequisites (activity-row task)) for prior = (gethash key index)
            when prior do
              (push prior (activity-predecessors task))
              (push task (activity-successors prior))
              (incf (activity-pending task)))
      (when (zerop (activity-pending task)) (push task ready)))
    (loop while ready for task = (pop ready) for days = (activity-duration task) do
      (push task reverse-order)
      (dolist (prior (activity-predecessors task))
        ;; Milestones mark close of business, without consuming an extra day.
        (setf (activity-start task) (max (activity-start task)
                                         (+ (activity-finish prior) (if (zerop days) 0 1)))))
      (setf (activity-start task) (work-boundary task (activity-start task) 1)
            (activity-finish task) (work-boundary task (activity-start task) 1 (max 1 days)))
      (when (activity-selected task) (setf finish (max (or finish 0) (activity-finish task))))
      (dolist (next (activity-successors task))
        (when (zerop (decf (activity-pending next))) (push next ready))))
    (unless (= (length tasks) (length reverse-order)) (error "Circular schedule."))
    (dolist (task reverse-order)
      (let ((limit (when (activity-selected task) finish)))
        (dolist (next (activity-successors task))
          (when (activity-latest next)
            (let ((bound (- (activity-latest next) (if (zerop (activity-duration next)) 0 1))))
              (setf limit (min (or limit bound) bound)))))
        (when limit
          (setf (activity-latest task)
                (work-boundary task limit -1 (max 1 (activity-duration task)))))))
    finish))

(defun activity-effort (task)
  (or (record-value (activity-row task) "effort")
      (* 480 (activity-duration task) (length (activity-people task)))))

(defun resource-calendar (person)
  (let ((week (or (record-value person "weekdays") "12345"))
        (leave (mapcar #'plan-day (module-words (or (record-value person "holidays") ""))))
        (minutes (or (record-value person "capacity") 480)))
    (lambda (day)
      (if (and (find (digit-char (1+ (mod day 7))) week) (not (member day leave))) minutes 0))))

(defun activity-loads (tasks &optional start end)
  ;; Split before filtering so shared tasks keep the same weight in every view.
  (let ((loads (make-hash-table :test #'equal)))
    (loop for task in tasks for row = (activity-row task) for people = (activity-people task)
          for days = (activity-duration task)
          when (and people (plusp days) (plusp (activity-effort task)) (not (finished-p row))) do
            (let ((share (/ (activity-effort task) days (length people))))
              (loop for day from (max (or start 0) (activity-start task))
                    to (min (or end (activity-finish task)) (activity-finish task))
                    when (working-p task day) do
                      (dolist (person people)
                        (let ((key (cons person day)))
                          (push (cons task share) (gethash key loads)))))))
    loads))

(defun capacity-conflicts (tasks)
  ;; Include other projects in the load, but only report days used by this scope.
  (let ((loads (activity-loads tasks)) (calendars (make-hash-table)) issues)
    (loop for (person . day) being the hash-keys of loads using (hash-value assignments)
          for calendar = (or (gethash person calendars)
                             (setf (gethash person calendars) (resource-calendar person)))
          for capacity = (funcall calendar day)
          for minutes = (reduce #'+ assignments :key #'cdr)
          when (and (> minutes capacity) (some (lambda (a) (activity-selected (car a))) assignments))
            do (push (format nil "~A / ~A: ~D of ~D min / ~{~A~^, ~}"
                             (plan-date day) (work-label person) (ceiling minutes) capacity
                             (loop for (task) in assignments collect (work-label (activity-row task)))) issues))
    (sort issues #'string<)))

(defun activity-percent (task)
  (if (finished-p (activity-row task)) 100 (or (record-value (activity-row task) "percent") 0)))

(defun forecast-costs (tasks day)
  (let ((totals (make-hash-table :test #'equal)))
    (labels ((add (unit key value)
               (let ((group (or (gethash unit totals)
                                (setf (gethash unit totals) (make-hash-table :test #'equal)))))
                 (incf (gethash key group 0) value))))
      (loop for task in tasks for row = (activity-row task) do
        (dolist (key '("estimate" "actual" "committed" "remaining"))
          (let ((text (record-value row key)))
            (when text
              (multiple-value-bind (amount unit) (module-amount text :money)
                (add unit key amount)
                (when (equal key "estimate")
                  (let ((elapsed (loop for d from (activity-start task) to (min day (activity-finish task))
                                       count (working-p task d))))
                    (add unit "planned" (* amount (/ elapsed (max 1 (activity-duration task)))))
                    (add unit "earned" (* amount (/ (activity-percent task) 100))))))))))
      (sort
       (loop for unit being the hash-keys of totals using (hash-value amounts)
             collect
               (labels ((value (key) (gethash key amounts 0))
                        (money (n) (rounded-money n unit)))
                 (let ((earned (value "earned")) (actual (value "actual")) (planned (value "planned")))
                   (format nil "~A estimate / ~A actual / ~A committed / ~A remaining~@[ / EAC ~A~] / PV ~A / EV ~A / CV ~A / SV ~A"
                           (money (value "estimate")) (money actual) (money (value "committed"))
                           (money (value "remaining"))
                           (when (gethash "remaining" amounts) (money (+ actual (value "remaining"))))
                           (money planned) (money earned)
                           (money (- earned actual)) (money (- earned planned))))))
       #'string<))))

(defun activity-card (task origin depth)
  (let* ((row (activity-row task)) (start (activity-start task)) (end (activity-finish task))
         (due (record-value row "due"))
         (slack (working-days task start (activity-latest task)))
         (prior (mapcar (lambda (p) (work-label (activity-row p))) (activity-predecessors task))))
    (report-fields
     "id" (id row) "title" (title row) "depth" depth "lane" (activity-lane task)
     "start" (plan-date start) "finish" (plan-date end) "offset" (- start origin)
     "span" (1+ (- end start)) "float" slack "duration" (activity-duration task)
     "percent" (activity-percent task) "effort" (activity-effort task) "spent" (or (record-value row "spent") 0)
     "late" (if (and due (string> (plan-date end) due)) 1 0) "due" (or due "")
     "detail" (format nil "~{~A~^ / ~}"
                      (remove nil (list (record-value row "phase") (record-value row "iteration")
                                        (when (activity-people task)
                                          (format nil "~{~A~^, ~}" (mapcar #'work-label (activity-people task))))
                                        (when prior (format nil "After ~{~A~^, ~}" prior))
                                        (when due (format nil "Due ~A" due)))))
     "predecessors" (coerce (prerequisites row) 'vector))))

(defun breakdown (selected origin)
  (let ((members (make-hash-table)) (children (make-hash-table)) pending result)
    (dolist (task selected) (setf (gethash (id (activity-row task)) members) t))
    (dolist (task selected)
      (let ((parent (second (first (record-links (activity-row task) "parent")))))
        (push task (gethash (and (gethash parent members) parent) children))))
    (dolist (root (gethash nil children)) (push (cons root 0) pending))
    (loop while pending do
      (destructuring-bind (task . depth) (pop pending)
        (push (activity-card task origin depth) result)
        (dolist (child (gethash (id (activity-row task)) children))
          (push (cons child (1+ depth)) pending))))
    (coerce (reverse result) 'vector)))

(defun project-outlook (rows scope tasks)
  (let ((members (if scope (scope-members scope rows) (work-scopes rows)))
        (by-project (make-hash-table)))
    (dolist (task tasks)
      (dolist (project (activity-projects task)) (push task (gethash (id project) by-project))))
    (coerce
     (loop for p in members when (equal "project" (record-kind p))
           collect
           (let* ((work (gethash (id p) by-project))
                  (finish (when work (plan-date (reduce #'max work :key #'activity-finish))))
                  (due (record-value p "due"))
                  (blocked (count "blocked" work :test #'equal :key #'activity-lane)))
             (report-fields
              "id" (id p) "title" (title p) "finish" (or finish "") "blocked" blocked
              "text" (format nil "~A / ~D of ~D done / ~D blocked~@[ / finish ~A~]~@[ / due ~A~]~:[~; / Late~]~@[ / budget ~A~]"
                             (work-label p) (count "done" work :test #'equal :key #'activity-lane)
                             (length work) blocked finish due (and due finish (string> finish due))
                             (record-value p "budget")))))
     'vector)))

(defun forecast (rows day &optional scope basis)
  (let* ((anchor (plan-day day))
         (group (when scope (or (find scope (work-scopes rows) :key #'id) (error "Unknown scope."))))
         (tasks (loop for item in (work-plan rows nil day) collect (scheduled-activity item scope anchor)))
         (finish (schedule-network tasks))
         (selected (remove-if-not #'activity-selected tasks))
         (start (when selected (reduce #'min selected :key #'activity-start)))
         (cards (breakdown selected start))
         (due (and group (record-value group "due"))))
    (report-fields
     "scope" (if group (work-label group) "All work") "scopeId" (or scope 0) "day" day "basis" basis
     "start" (if start (plan-date start) "") "finish" (if finish (plan-date finish) "")
     "span" (if start (1+ (- finish start)) 0) "items" cards
     "deadline" (or due "") "late" (if (and due finish (string> (plan-date finish) due)) 1 0)
     "budget" (or (and group (record-value group "budget")) "")
     "critical" (count 0 cards :key (lambda (card) (gethash "float" card)))
     "effort" (loop for c across cards sum (gethash "effort" c))
     "spent" (loop for c across cards sum (gethash "spent" c))
     "projects" (project-outlook rows scope selected)
     "conflicts" (coerce (capacity-conflicts tasks) 'vector)
     "costs" (coerce (forecast-costs selected anchor) 'vector))))

(defun compare-forecasts (now before)
  (let ((old (make-hash-table)) (changes nil))
    (loop for card across (gethash "items" before) do (setf (gethash (gethash "id" card) old) card))
    (loop for card across (gethash "items" now) for key = (gethash "id" card)
          for prior = (gethash key old) do
            (cond (prior
                   (let ((delta (- (plan-day (gethash "finish" card)) (plan-day (gethash "finish" prior)))))
                     (setf (gethash "delta" card) delta)
                     (unless (zerop delta)
                       (push (format nil "~A #~D: ~@D calendar days" (gethash "title" card) key delta) changes)))
                   (remhash key old))
                  (t (push (format nil "Added: ~A #~D" (gethash "title" card) key) changes))))
    (loop for card being the hash-values of old do
      (push (format nil "Removed: ~A #~D" (gethash "title" card) (gethash "id" card)) changes))
    (setf (gethash "baseline" now) (gethash "basis" before)
          (gethash "previousFinish" now) (gethash "finish" before)
          (gethash "changes" now) (coerce (sort changes #'string<) 'vector))
    now))

(defun read-forecast (book &key scope at compare)
  (with-store (writer current book)
    (multiple-value-bind (view day) (reporting-point current at)
      (let ((now (forecast (snapshot-items view t) day scope (tx:basis-tx-id view))))
        (when (and compare (plusp (length compare)))
          (multiple-value-bind (prior prior-day) (reporting-point current compare)
            (when (or (> (tx:basis-tx-id prior) (tx:basis-tx-id view)) (string> prior-day day))
              (error "Baseline is later than plan."))
            (compare-forecasts now (forecast (snapshot-items prior t) prior-day scope (tx:basis-tx-id prior)))))
        now))))

(defun forecast-lines (data)
  (append
   (list (format nil "~A / b~D / ~A to ~A / ~D critical / ~D planned, ~D spent (min)"
                 (gethash "scope" data) (gethash "basis" data) (gethash "start" data) (gethash "finish" data)
                 (gethash "critical" data) (gethash "effort" data) (gethash "spent" data)))
   (when (plusp (length (gethash "deadline" data)))
     (list (format nil "Deadline ~A~:[~; / forecast late~]" (gethash "deadline" data) (plusp (gethash "late" data)))))
   (when (plusp (length (gethash "budget" data))) (list (format nil "Budget ~A" (gethash "budget" data))))
   (loop for p across (gethash "projects" data) collect (gethash "text" p))
   (coerce (gethash "costs" data) 'list)
   (when (gethash "baseline" data)
     (list (format nil "Baseline b~D / finish ~A" (gethash "baseline" data) (gethash "previousFinish" data))))
   (coerce (gethash "changes" data) 'list)
   (loop for issue across (gethash "conflicts" data) collect (format nil "Over capacity: ~A" issue))
   (loop for card across (gethash "items" data)
         collect (format nil "~A to ~A / ~A / ~D% / ~A#~D ~A~:[~; / Late~] ~A"
                         (gethash "start" card) (gethash "finish" card)
                         (if (zerop (gethash "float" card)) "Critical" (format nil "Float ~D" (gethash "float" card)))
                         (gethash "percent" card) (make-string (* 2 (gethash "depth" card)) :initial-element #\Space)
                         (gethash "id" card) (gethash "title" card) (plusp (gethash "late" card)) (gethash "detail" card)))))

(defun save-forecast (book data name)
  (create-note book name :text (format nil "* Project baseline~%~{  - ~A~%~}" (forecast-lines data))
               :fields (list (list "forecast/basis" (princ-to-string (gethash "basis" data)))
                             (list "forecast/scope" (princ-to-string (gethash "scopeId" data))))))

(in-package #:hypomnema)

(defun planning-team (rows scope tasks)
  "Include explicit members even on idle days. A person record alone is not staff."
  (let ((members (make-hash-table)))
    (dolist (row (if scope (scope-members scope rows) (work-scopes rows)))
      (loop for (nil key) in (record-links row "member") do (setf (gethash key members) t)))
    (dolist (task tasks)
      (when (activity-selected task)
        (dolist (person (activity-people task)) (setf (gethash (id person) members) t))))
    (sort (loop for row in rows when (and (gethash (id row) members) (equal (record-kind row) "person"))
                  collect row)
          #'string-lessp :key #'work-label)))

(defun person-load (person loads start end)
  (let ((calendar (resource-calendar person))
        (capacity 0) (inside 0) (outside 0) (free 0) (excess 0) (conflicts 0) days)
    (loop for day from start to end
          for assignments = (gethash (cons person day) loads)
          for limit = (funcall calendar day)
          for local = (loop for (task . share) in assignments when (activity-selected task) sum share)
          for total = (loop for pair in assignments sum (cdr pair))
          for balance = (- limit total) do
            ;; Never cancel an overloaded Tuesday against spare time on Friday.
            (incf capacity limit)
            (incf inside local)
            (incf outside (- total local))
            (incf free (max 0 balance))
            (incf excess (max 0 (- balance)))
            (when (minusp balance) (incf conflicts))
            (push (report-fields
                   "date" (plan-date day) "capacity" limit "booked" (ceiling total)
                   "free" (max 0 (floor balance)) "excess" (max 0 (ceiling (- balance)))
                   "work" (coerce
                           (loop for (task . share) in assignments for row = (activity-row task)
                                 collect (report-fields "id" (id row) "title" (title row)
                                                        "minutes" (ceiling share)
                                                        "outside" (if (activity-selected task) 0 1)))
                           'vector))
                  days))
    ;; Display whole minutes only after summing exact shares. Keep both parts
    ;; consistent with the booked total when the last minute is shared.
    (let ((booked (ceiling (+ inside outside))) (local (ceiling inside)))
      (report-fields "id" (id person) "name" (title person) "capacity" capacity
                     "inside" local "outside" (- booked local) "booked" booked
                     "free" (floor free) "excess" (ceiling excess) "conflicts" conflicts
                     "days" (coerce (reverse days) 'vector)))))

(defun capacity-report (rows scope day basis from days)
  (check-type days (integer 1 366))
  (let* ((start (plan-day (or from day))) (end (+ start days -1))
         (group (when scope (or (find scope (work-scopes rows) :key #'id) (error "Unknown scope."))))
         (anchor (plan-day day))
         (tasks (loop for item in (work-plan rows nil day) collect (scheduled-activity item scope anchor))))
    (valid-date (plan-date end))
    (schedule-network tasks)
    (let* ((loads (activity-loads tasks start end))
           (team (planning-team rows scope tasks))
           (people (loop for person in team collect (person-load person loads start end)))
           (unassigned
             (loop for task in tasks for row = (activity-row task)
                   when (and (activity-selected task) (null (activity-people task))
                             (plusp (activity-duration task)) (not (finished-p row))
                             (loop for d from (max start (activity-start task)) to (min end (activity-finish task))
                                   thereis (working-p task d)))
                     collect (report-fields "id" (id row) "title" (title row)))))
      (report-fields "scope" (if group (work-label group) "All work") "scopeId" (or scope 0)
                     "day" day "basis" basis "start" (plan-date start) "end" (plan-date end)
                     "people" (coerce people 'vector) "unassigned" (coerce unassigned 'vector)
                     "conflicts" (loop for p in people sum (gethash "conflicts" p))
                     "free" (loop for p in people sum (gethash "free" p))
                     "excess" (loop for p in people sum (gethash "excess" p))))))

(defun read-capacity (book &key scope from (days 28) at)
  ;; The observation date anchors undated tasks. Moving the window must not move work.
  (with-store (writer current book)
    (multiple-value-bind (view day) (reporting-point current at)
      (capacity-report (snapshot-items view t) scope day (tx:basis-tx-id view) from days))))

(defun capacity-lines (data)
  (append
   (list (format nil "~A / b~D / ~A to ~A / ~D min free / ~D min over / ~D person-day~:P over capacity"
                 (gethash "scope" data) (gethash "basis" data) (gethash "start" data) (gethash "end" data)
                 (gethash "free" data) (gethash "excess" data) (gethash "conflicts" data)))
   (loop for p across (gethash "people" data) append
     (cons (format nil "~A #~D / ~D in scope, ~D outside / ~D of ~D min / ~D free / ~D over"
                   (gethash "name" p) (gethash "id" p) (gethash "inside" p) (gethash "outside" p)
                   (gethash "booked" p) (gethash "capacity" p) (gethash "free" p) (gethash "excess" p))
           (loop for cell across (gethash "days" p) when (plusp (gethash "excess" cell))
                   collect (format nil "  ~A / ~D min over / ~{~A~^, ~}"
                                   (gethash "date" cell) (gethash "excess" cell)
                                   (loop for w across (gethash "work" cell)
                                         collect (format nil "~A #~D~:[~; (outside)~]" (gethash "title" w)
                                                         (gethash "id" w) (plusp (gethash "outside" w))))))))
   (loop for row across (gethash "unassigned" data)
         collect (format nil "Unassigned: ~A #~D" (gethash "title" row) (gethash "id" row)))))

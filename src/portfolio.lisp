(in-package #:hypomnema)

(defun project-priorities (members tasks anchor)
  (let ((open (make-hash-table)))
    (dolist (task tasks)
      (unless (finished-p (activity-row task))
        (dolist (project (activity-projects task)) (push task (gethash (id project) open)))))
    (labels ((rank-project (project)
               (let* ((work (gethash (id project) open))
                      (ratings (loop for field in '("commercial" "strategic" "risk")
                                     collect (record-value project field)))
                      (dates (remove nil (cons (record-value project "due")
                                              (loop for task in work collect (record-value (activity-row task) "due")))))
                      (due (first (sort dates #'string<)))
                      (left (when due (if (string< due "1900-01-01") -1 (- (plan-day due) anchor))))
                      (urgency (cond ((not left) 0) ((<= left 0) 5) ((<= left 7) 4)
                                     ((<= left 14) 3) ((<= left 30) 2) (t 1)))
                      (effort (loop for task in work sum (activity-effort task)))
                      (unknown (count-if (lambda (task) (and (plusp (activity-duration task))
                                                             (null (activity-people task))
                                                             (not (record-value (activity-row task) "effort")))) work))
                      (ease (if (or (not work) (plusp unknown)) 0 (max 0 (- 10 (floor effort 480)))))
                      (score (+ (* 4 urgency) ease
                                (loop for value in ratings for weight in '(6 5 3) sum (* weight (or value 0))))))
                 (report-fields "id" (id project) "title" (title project) "score" score
                                "commercial" (or (first ratings) -1) "strategic" (or (second ratings) -1)
                                "risk" (or (third ratings) -1) "urgency" urgency "due" (or due "")
                                "effort" effort "ease" ease "unknown" unknown "open" (length work)))))
      (coerce (stable-sort (loop for p in members
                                 when (and (equal "project" (record-kind p))
                                           (not (equal "false" (property p "field/active/boolean"))))
                                 collect (rank-project p))
                           #'> :key (lambda (p) (gethash "score" p))) 'vector))))

(defun portfolio-options (scope start days &optional person weekdays minutes rate)
  (report-fields "scope" (or scope 0) "start" (or start (today)) "days" days
                 "person" (or person 0) "weekdays" weekdays "minutes" minutes "rate" rate))

(defun review-loads (loads team start end options)
  ;; Keep the offer separate from real assignments. The same balance function
  ;; drives the comparison and tests each alternative against the entire team.
  (let* ((key (gethash "person" options 0))
         (person (unless (eql 0 key) (or (find key team :key #'id) (error "Choose a team member."))))
         (minutes (gethash "minutes" options)) (week (gethash "weekdays" options))
         (calendars (make-hash-table)) (conflicts nil) (affected (make-hash-table))
         (before 0) (after 0) (free 0) (spare 0) (count 0) (clashes 0))
    (when person
      (check-planning-field "person" "weekdays" week)
      (check-type minutes (integer 1 1440)))
    (labels ((offer (who date)
               (if (and (eq person who) (find (digit-char (1+ (mod date 7))) week)) minutes 0))
             (balance (who date &optional skip)
               (- (funcall (gethash who calendars) date)
                  (offer who date)
                  (loop for (task . share) in (gethash (cons who date) loads)
                        unless (eq task skip) sum share))))
      (dolist (who team)
        (setf (gethash who calendars) (resource-calendar who))
        (loop for date from start to end
              for added = (offer who date)
              for now = (balance who date) for old = (+ now added) do
                (incf before (max 0 (- old))) (incf after (max 0 (- now)))
                (incf free (max 0 old)) (incf spare (max 0 now))
                (when (plusp added) (incf count))
                (when (minusp now)
                  (when (plusp added) (incf clashes))
                  (let ((jobs (gethash (cons who date) loads)))
                    (loop for (task) in jobs do (setf (gethash task affected) t))
                    (push (report-fields "date" (plan-date date) "person" (work-label who)
                                         "before" (max 0 (ceiling (- old))) "after" (ceiling (- now))
                                         "added" added
                                         "work" (coerce (loop for (task) in jobs
                                                              collect (work-label (activity-row task))) 'vector))
                          conflicts)))))
      (let ((fee (when person
                   (unless (plusp count) (error "No proposed working days in this window."))
                   (multiple-value-bind (rate unit) (module-amount (gethash "rate" options) :money)
                     (unless (plusp rate) (error "Use a positive day rate."))
                     (rounded-money (* count rate) unit)))))
        (values (report-fields "before" (ceiling before) "after" (ceiling after)
                               "extra" (ceiling (- after before)) "free" (floor free) "spare" (floor spare)
                               "fee" (or fee "") "days" count "clashes" clashes
                               "conflicts" (coerce (nreverse conflicts) 'vector))
                affected #'balance)))))

(defun levelling-options (task team balance start end)
  "Return independent alternatives, never a batch of mutually assumed changes."
  (let* ((row (activity-row task)) (people (activity-people task)) (projects (activity-projects task))
         (first (activity-start task)) (last (activity-finish task)) (days (activity-duration task))
         (share (/ (activity-effort task) days (length people))) suggestions)
    (unless (and (equal (activity-lane task) "ready") (<= start first last end)
                 (zerop (activity-percent task)) (zerop (or (record-value row "spent") 0)))
      (return-from levelling-options nil))
    (labels ((fits (who date finish)
               (loop for d from date to finish
                     always (or (not (working-p task d)) (>= (funcall balance who d task) share))))
             (suggest (target date finish assignees)
               (push (report-fields "id" (id row) "title" (title row) "target" target
                                    "from" (plan-date first) "start" (plan-date date) "end" (plan-date finish)
                                    "before" (format nil "~{~A~^, ~}" (mapcar #'work-label people))
                                    "after" (format nil "~{~A~^, ~}" (mapcar #'work-label assignees)))
                     suggestions)))
      ;; A move must leave every successor, including outside work, at its
      ;; original start and must respect task and project deadlines.
      (let ((limit end))
        (loop for job in (cons row projects) for due = (record-value job "due")
              when due do (setf limit (min limit (if (string< due "1900-01-01") -1 (plan-day due)))))
        (dolist (next (activity-successors task))
          (setf limit (min limit (- (activity-start next) (if (zerop (activity-duration next)) 0 1)))))
        (loop for d from (1+ first) to limit when (working-p task d) do
          (let ((finish (work-boundary task d 1 days)))
            (when (> finish limit) (return))
            (when (every (lambda (who) (fits who d finish)) people)
              (suggest (plan-date d) d finish people)
              (return)))))
      (when (and projects (null (rest people)))
        (dolist (who team)
          (when (and (not (eq who (first people)))
                     (every (lambda (p) (find (id who) (record-links p "member") :key #'second)) projects)
                     (fits who first last))
            (suggest (format nil "person:~D" (id who)) first last (list who))
            (return))))
      (nreverse suggestions))))

(defun portfolio-review (view options)
  (check-type (gethash "days" options) (integer 1 366))
  (let* ((scope (gethash "scope" options 0)) (days (gethash "days" options))
         (day (today)) (anchor (plan-day day)) (start (plan-day (gethash "start" options)))
         (end (+ start days -1))
         (rows (snapshot-items view t)) (key (unless (eql scope 0) scope))
         (members (if key (scope-members key rows) (work-scopes rows)))
         (tasks (loop for item in (work-plan rows nil day) collect (scheduled-activity item key anchor)))
         (team (planning-team rows key tasks)))
    (valid-date (plan-date end))
    (schedule-network tasks)
    (multiple-value-bind (load affected balance)
        (review-loads (activity-loads tasks start end) team start end options)
      (let ((moves (loop for task in tasks
                         when (and (activity-selected task) (gethash task affected))
                           append (levelling-options task team balance (max start anchor) end))))
        (report-fields "basis" (tx:basis-tx-id view) "day" day "scopeId" scope
                       "start" (plan-date start) "end" (plan-date end) "load" load
                       "team" (coerce (loop for who in team collect (report-fields "id" (id who) "name" (work-label who))) 'vector)
                       "unassigned" (loop for task in tasks count
                                      (and (activity-selected task) (not (activity-people task))
                                           (not (finished-p (activity-row task))) (plusp (activity-duration task))
                                           (loop for date from (max start (activity-start task))
                                                 to (min end (activity-finish task)) thereis (working-p task date))))
                       "moves" (coerce moves 'vector) "projects" (project-priorities members tasks anchor))))))

(defun read-portfolio (book options)
  (with-store (writer view book) (portfolio-review view options)))

(defun portfolio-lines (review)
  (let ((load (gethash "load" review)))
    (append
     (list (format nil "Preview b~D / ~A to ~A / ~D unassigned"
                   (gethash "basis" review) (gethash "start" review) (gethash "end" review)
                   (gethash "unassigned" review))
           (format nil "Team: ~D to ~D min free / ~D to ~D min over"
                   (gethash "free" load) (gethash "spare" load) (gethash "before" load) (gethash "after" load)))
     (when (plusp (gethash "days" load))
       (list (format nil "Offer: ~D days / ~A gross / ~D days clash / ~D extra min over"
                     (gethash "days" load) (gethash "fee" load) (gethash "clashes" load) (gethash "extra" load))))
     (loop for c across (gethash "conflicts" load)
           collect (format nil "~A / ~A / ~D to ~D min over / ~{~A~^, ~}"
                           (gethash "date" c) (gethash "person" c) (gethash "before" c) (gethash "after" c)
                           (coerce (gethash "work" c) 'list)))
     (loop for m across (gethash "moves" review)
           collect (format nil "Option #~D ~A / ~A ~A to ~A ~A / target ~A"
                           (gethash "id" m) (gethash "title" m) (gethash "from" m) (gethash "before" m)
                           (gethash "start" m) (gethash "after" m) (gethash "target" m)))
     (loop for p across (gethash "projects" review)
           collect (format nil "~D/100 ~A #~D / commercial ~A, strategic ~A, risk ~A, urgency ~D / ~D min, ~D unknown"
                           (gethash "score" p) (gethash "title" p) (gethash "id" p)
                           (let ((v (gethash "commercial" p))) (if (minusp v) "?" v))
                           (let ((v (gethash "strategic" p))) (if (minusp v) "?" v))
                           (let ((v (gethash "risk" p))) (if (minusp v) "?" v))
                           (gethash "urgency" p) (gethash "effort" p) (gethash "unknown" p))))))

(defun approve-move (book options basis task target)
  ;; A change to another project or a person's leave can invalidate a move.
  (change-record book (find-record book task)
    (lambda (row view)
      (unless (eql basis (tx:basis-tx-id view)) (error 'stale-edit))
      (let ((review (portfolio-review view options)))
        (unless (loop for move across (gethash "moves" review)
                      thereis (and (eql task (gethash "id" move)) (equal target (gethash "target" move))))
          (error "Not a current suggestion. Review capacity again."))
        (property-changes task (properties row)
          (if (uiop:string-prefix-p "person:" target)
              (list (list (format nil "link/assignee/~D" (second (first (record-links row "assignee")))) nil)
                    (list (format nil "link/assignee/~A" (subseq target 7)) "yes"))
              (list (scalar-change "work-item" "start" target))))))))

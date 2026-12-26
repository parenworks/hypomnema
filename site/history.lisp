;;;; A fixed example project. Only its final immutable basis survives setup.
(in-package #:hypomnema.site)

(defparameter *weekdays* '("Monday" "Tuesday" "Wednesday" "Thursday" "Friday"))

(defun chart-history ()
  (let* ((schema (kairos:defschema
                   (:chart/status :db.type/string)
                   (:chart/note :db.type/string)
                   (:chart/decision :db.type/string)
                   (:task/title :db.type/string)
                   (:task/done :db.type/boolean)))
         (writer (tx:make-transactor :schema schema)))
    (flet ((record-day (status note decision &rest changes)
             (tx:transact writer
                          (list* (kairos:make-datom 1 :chart/status status)
                                 (kairos:make-datom 1 :chart/note note)
                                 (kairos:make-datom 1 :chart/decision decision)
                                 (loop for (id attr value) in changes
                                       collect (kairos:make-datom id attr value))))))
      (record-day "Research"
                  "Ferry crews compare the harbour gauge with the printed tide table by hand. They want to see both readings on one chart."
                  "Use the west pier log for the first comparison."
                  '(2 :task/title "Interview the ferry crew") '(2 :task/done t)
                  '(3 :task/title "Agree on the chart requirements"))
      (record-day "Requirements agreed"
                  "The crew needs a full day of readings, a clear time zone and a printout for the wheelhouse."
                  "Show local harbour time on both curves."
                  '(3 :task/done t) '(4 :task/title "Build the chart")
                  '(5 :task/title "Check against the pier log") '(6 :task/title "Approve the release"))
      (record-day "In development"
                  "The first build plots both curves from sample readings. The harbour office has sent the original gauge file."
                  "Compare the build with the handwritten log before signing off."
                  '(4 :task/done t))
      (record-day "Release blocked"
                  "The chart puts high water an hour early. The gauge library returns UTC, but the pier log uses local summer time."
                  "Hold the release until the chart and the log agree."
                  '(7 :task/title "Convert gauge readings to local time"))
      (record-day "Release approved"
                  "The updated importer converts UTC to harbour time. High water now matches the pier log on all seven test days."
                  "Approve the chart for the ferry crew and keep the seven days as a regression test."
                  '(5 :task/done t) '(6 :task/done t) '(7 :task/done t)))
    (let ((basis (tx:transactor-db writer)))
      (assert (= (tx:basis-tx-id basis) (length *weekdays*)))
      basis)))

(defparameter *chart-history* (chart-history))

(defun history-page (day)
  ;; Read even the task titles at the chosen basis: a later task must not
  ;; appear as an unchecked item before anyone identified it.
  (let* ((view (tx:db-as-of *chart-history* (1+ (position day *weekdays* :test #'equal))))
         (chart (tx:view-pull view 1))
         (tasks (loop for id in '(2 3 4 7 5 6)
                      for task = (tx:view-pull view id)
                      when (getf task :task/title) collect task))
         (done (count-if (lambda (task) (getf task :task/done)) tasks)))
    (spinneret:with-html-string
      (:div :class "log-entry"
        (:p :class "label" day " / " (format nil "Revision ~D" (tx:basis-tx-id view)))
        (:h3 (getf chart :chart/status))
        (:p (getf chart :chart/note))
        (:p :class "decision" (:strong "Decision: ") (getf chart :chart/decision)))
      (:div :class "log-tasks"
        (:h4 "Release checklist" (:span (format nil "~D of ~D" done (length tasks))))
        (:ul
          (dolist (task tasks)
            (let ((complete (getf task :task/done)))
              (:li :class (if complete "complete" "pending")
                (:span :class "sr-only" (if complete "Done: " "Open: "))
                (getf task :task/title)))))))))

(defun timeline ()
  (spinneret:with-html-string
    (:fieldset :class "days" :aria-label "Show the project as of"
      (dolist (day *weekdays*)
        (:label
          (:input :type "radio" :name "weekday" :value day :aria-label day
                  :checked (equal day "Thursday"))
          (:span (:span (subseq day 0 3)) (:span :class "suffix" (subseq day 3))))))
    (:div :id "snapshot" :aria-live "polite" :aria-atomic "true"
      (:raw (history-page "Thursday")))))

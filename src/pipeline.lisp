(in-package #:hypomnema)

(defun opportunity-p (note)
  (property note "opportunity"))

(defun opportunity-fields (note)
  (when (opportunity-p note)
    (loop for name in '("contact" "stage" "type" "value")
          collect (property note name))))

(defun save-opportunity (book note name &key (contact "") (stage "") (type "") (value ""))
  "Create an opportunity or add the fields to an existing note in one revision."
  (single-line name)
  (let ((fields (cons (list "opportunity" "yes")
                      (loop for key in '("contact" "stage" "type" "value")
                            for field in (list contact stage type value)
                            for text = (string-trim '(#\Space #\Tab) (single-line field :empty t))
                            collect (list key (unless (equal text "") text))))))
    (if note
        (change-note book note
          (lambda (current)
            (append (unless (equal name (title current))
                      (list (d:make-datom (id current) :note/title name)))
                    (property-changes (id current) (properties current) fields))))
        (create-note book name :fields fields))))

(defun add-follow-up (book parent action day &key (time "") (lead ""))
  "Keep each commitment on its own schedule, with a live reference to the original."
  (day-time day)
  (let ((key (id (find-note book (id parent)))))
    (multiple-value-bind (spec extras)
        (schedule-fields nil nil day time "" "" lead "" "" "mint")
      (multiple-value-bind (date fields) (parse-plan spec)
        (create-note book action :text (format nil "[[hypo:~D]]" key) :scheduled date
                     :fields (list* (list "follow-up" (princ-to-string key)) (append fields extras)))))))

(defun follow-up-day (note)
  "Earliest outstanding occurrence. A subsequent calendar edit can add recurrence."
  (when (and (property note "follow-up") (scheduled note))
    (loop for day = (scheduled note) then (shift-day day 1)
          while (= 10 (length day))
          when (and (scheduled-on-p note day) (not (completed-on-p note day))) return day
          unless (property note "repeat") return nil)))

(defun follow-ups (notes)
  ;; Compute the date once per action rather than during comparisons.
  (mapcar #'cdr
          (stable-sort
           (loop for note in notes for day = (follow-up-day note)
                 when day collect (cons (concatenate 'string day (or (property note "time") "")) note))
           #'string< :key #'car)))

(defun pipeline (notes &optional (actions (follow-ups notes)))
  "Opportunities in next-action order, then those without an open action."
  (let ((by-id (make-hash-table :test #'equal)) ordered)
    (dolist (note notes)
      (when (opportunity-p note) (setf (gethash (princ-to-string (id note)) by-id) note)))
    (loop for action in actions for key = (property action "follow-up")
          for note = (gethash key by-id)
          when note do (push note ordered) (remhash key by-id))
    (nconc (nreverse ordered)
           (loop for note in notes when (gethash (princ-to-string (id note)) by-id) collect note))))

(defun next-action (note actions)
  (find (princ-to-string (id note)) actions :key (lambda (n) (property n "follow-up")) :test #'equal))

(defun follow-up-parent (note notes)
  (let ((key (property note "follow-up")))
    (when key (find (parse-integer key) notes :key #'id))))

(defun matches-opportunity (note query)
  (some (lambda (s) (and s (search query s :test #'char-equal))) (opportunity-fields note)))

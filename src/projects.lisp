(in-package #:hypomnema)

(defun add-work (book project category title &optional due)
  "Create a work item and its project membership in the same revision."
  (check-type project (integer 1))
  (insert-record book "work-item" title
                 (list* (list "category" category) '("state" "ready")
                        (when due (list (list "due" due))))
                 project))

(defun work-scopes (rows)
  (sort (loop for row in rows
              when (member (record-kind row) '("project" "programme") :test #'equal)
                collect row)
        #'< :key #'id))

(defun work-label (row)
  (format nil "~A #~D" (title row) (id row)))

(defun crm-projects (note rows)
  (loop for row in (work-scopes rows)
        when (find (id note) (record-links row "document") :key #'second) collect row))

(defun scope-members (scope rows)
  (let ((scopes (work-scopes rows)))
    (unless (find scope scopes :key #'id) (error "Choose a project or programme ID."))
    (loop for row in scopes
          when (or (= (id row) scope)
                   (and (equal "project" (record-kind row))
                        (find scope (record-links row "programme") :key #'second))) collect row)))

(defun project-directory (scope rows notes)
  "Include direct programme links and member projects, never infer an employer's commitments."
  (let ((seen (make-hash-table)))
    (dolist (row (scope-members scope rows))
      (dolist (link (record-links row "document"))
        (setf (gethash (second link) seen) t)))
    (sort (loop for note in notes when (and (gethash (id note) seen) (crm-entry-p note))
                  collect note)
          #'string-lessp :key #'title)))

(defun work-plan (rows &optional scope (day (today)))
  "Resolve all links before filtering. One row per item, even in a shared programme."
  (let ((index (make-hash-table)))
    (dolist (row rows) (setf (gethash (id row) index) row))
    (when (and scope (not (find scope (work-scopes rows) :key #'id)))
      (error "Choose a project or programme ID."))
    (labels ((linked (row role)
               (loop for (nil key) in (record-links row role)
                     for target = (gethash key index) when target collect target))
             (entry (row)
               (let* ((projects (linked row "project"))
                      (scopes (remove-duplicates
                               (append (mapcar #'id projects)
                                       (loop for p in projects append (mapcar #'id (linked p "programme"))))))
                      (due (record-value row "due"))
                      (blocked (unless (finished-p row)
                                 (remove-if #'finished-p (linked row "depends-on")))))
                 (when (or (null scope) (member scope scopes))
                   (list :row row :scopes scopes :projects projects
                         :assignees (linked row "assignee") :blocked blocked
                         :category (or (record-value row "category") "task")
                         :lane (if blocked "blocked" (or (record-value row "state") "ready"))
                         :due due :overdue (and due (not (finished-p row)) (string< due day)))))))
      (sort (loop for row in rows when (equal (record-kind row) "work-item")
                    append (let ((item (entry row))) (when item (list item))))
            #'< :key (lambda (item) (id (getf item :row)))))))

(defun work-groups (items mode)
  "Return ordered (heading . entries) pairs. Undated items remain visible."
  (cond ((equal mode "list") (list (cons "Work" items)))
        ((equal mode "board")
         (loop for lane in '("ready" "doing" "blocked" "done")
               collect (cons lane (loop for item in items when (equal lane (getf item :lane)) collect item))))
        ((equal mode "schedule")
         (let ((dates (make-hash-table :test #'equal)))
           (dolist (item items) (push item (gethash (or (getf item :due) "Undated") dates)))
           (loop for date in (sort (loop for k being the hash-keys of dates collect k) #'string<)
                 collect (cons date (reverse (gethash date dates))))))
        (t (error "Choose list, board or schedule."))))

(defpackage #:hypomnema.extensions
  (:use #:cl #:hypomnema)
  (:export #:define-command #:define-sidebar-view #:extension #:label #:identifier
           #:command #:sidebar-view #:register-extension #:execute #:select-documents
           #:invoke #:commands #:views #:load-extensions #:find-command #:find-view
           #:define-record-type #:extend-record-type #:record-types #:find-record-type #:schema-fields
           #:define-record-view #:record-view #:record-views #:find-record-view #:select-records))

(in-package #:hypomnema.extensions)

(defclass extension ()
  ((identifier :initarg :identifier :reader identifier)
   (label :initarg :label :reader label)
   (function :initarg :function :reader implementation)))

(defclass command (extension) ())
(defclass sidebar-view (extension) ())
(defclass record-view (extension) ())
(defclass record-schema (extension)
  ((fields :initarg :fields :reader schema-fields)))
(defvar *registry* nil)

(defun field-name (name)
  (let ((key (string-downcase name)))
    (unless (cl-ppcre:scan "^[a-z][a-z0-9-]{0,63}\\z" key)
      (error "Use a name starting with a letter, then letters, digits or hyphens."))
    key))

(defun make-schema (name label fields)
  (let ((seen nil))
    (make-instance 'record-schema :identifier (field-name name) :label label
      :fields
      (loop for (name kind target . extra) in fields for key = (field-name name) collect
        (progn
          (when (or extra (member key seen :test #'equal) (equal key "document")
                    (not (member kind '(:text :integer :date :boolean :relation :money :quantity :minutes)))
                    (if (eq kind :relation) (not target) target))
            (error "Invalid or duplicate field: ~A" key))
          (push key seen)
          (list key kind (and target (field-name target))))))))

(defparameter *builtins*
  (list (make-schema 'subject "Subject" '((description :text) (related :relation subject)))
        (make-schema 'person "Person" '((role :text) (capacity :minutes) (knows :relation person)
                                        (weekdays :text) (holidays :text)))
        (make-schema 'project "Project" '((status :text) (due :date) (priority :integer)
                                          (commercial :integer) (strategic :integer) (risk :integer)
                                          (active :boolean) (start :date) (weekdays :text) (holidays :text)
                                          (budget :money) (objective :text) (scope :text) (exclusions :text)
                                          (assumptions :text) (acceptance :text) (method :text)
                                          (sponsor :relation person) (member :relation person)
                                          (related :relation project) (programme :relation programme)))
        (make-schema 'programme "Programme" '((goal :text) (due :date) (lead :relation person)
                                              (budget :money) (benefits :text)))
        (make-schema 'work-item "Work item"
                     '((category :text) (state :text) (due :date) (detail :text)
                       (start :date) (duration :integer) (weekdays :text) (holidays :text)
                       (effort :minutes) (spent :minutes) (percent :integer)
                       (estimate :money) (actual :money) (committed :money) (remaining :money)
                       (phase :text) (iteration :text) (acceptance :text)
                       (project :relation project) (assignee :relation person) (parent :relation work-item)
                       (depends-on :relation work-item)))
        (make-schema 'portfolio "Portfolio"
                     '((goal :text) (due :date) (budget :money)
                       (project :relation project) (programme :relation programme)
                       (member :relation person)))))

(defmacro define-record-type (name label &body fields)
  `(register-extension (make-schema ',name ,label ',fields)))

(defun record-types ()
  (let ((custom (remove-if-not (lambda (e) (typep e 'record-schema)) *registry*)))
    (append (loop for schema in *builtins*
                  collect (or (find (identifier schema) custom :key #'identifier :test #'equal) schema))
            (loop for schema in custom
                  unless (find (identifier schema) *builtins* :key #'identifier :test #'equal)
                    collect schema))))

(defun find-record-type (key)
  (find key (record-types) :key #'identifier :test #'equal))

(defun extend-schema (name fields)
  (let* ((key (field-name name))
         (base (or (find-record-type key) (error "Define ~A before extending it." key)))
         (replacement (make-schema key (label base) (append (schema-fields base) fields))))
    ;; Replace only this load's registration. Never mutate the built-in schema.
    (setf *registry* (cons replacement (remove base *registry*)))
    replacement))

(defmacro extend-record-type (name &body fields)
  `(extend-schema ',name ',fields))

(defun register-extension (entry)
  (check-type entry (or command sidebar-view record-schema record-view))
  (let ((key (identifier entry)))
    (hypomnema::single-line (label entry))
    (hypomnema::single-line key)
    (when (if (typep entry 'record-schema) (find-record-type key)
              (find-if (lambda (e) (and (not (typep e 'record-schema)) (equal key (identifier e)))) *registry*))
      (error "Duplicate extension name: ~A" key))
    (push entry *registry*)
    entry))

(defun register (class name title function)
  (register-extension (make-instance class :identifier (string-downcase (symbol-name name))
                                           :label title :function function)))

(defmacro define-command (name title (book note) &body body)
  `(register 'command ',name ,title (lambda (,book ,note) ,@body)))

(defmacro define-sidebar-view (name title (notes) &body body)
  `(register 'sidebar-view ',name ,title (lambda (,notes) ,@body)))

(defmacro define-record-view (name title (records) &body body)
  `(register 'record-view ',name ,title (lambda (,records) ,@body)))

(defgeneric invoke (extension &rest arguments))
(defgeneric execute (command book note))
(defgeneric select-documents (view notes))
(defgeneric select-records (view records))

(defmethod select-records ((view record-view) records)
  (funcall (implementation view) records))

(defmethod invoke ((view record-view) &rest arguments)
  (let* ((all (first arguments)) (result (select-records view (copy-list all))))
    (unless (and (listp result) (every (lambda (r) (member r all)) result))
      (error "A record view must select from the supplied snapshot."))
    (copy-list result)))

(defun record-views () (remove-if-not (lambda (e) (typep e 'record-view)) *registry*))
(defun find-record-view (name)
  (or (find name (record-views) :key #'identifier :test #'equal)
      (error "Unknown record view: ~A" name)))

(defmethod execute ((command command) book note)
  (funcall (implementation command) book note))

(defmethod select-documents ((view sidebar-view) notes)
  (funcall (implementation view) notes))

(defmethod invoke ((command command) &rest arguments)
  (let ((result (apply #'execute command arguments)))
    (check-type result document)
    result))

(defmethod invoke ((view sidebar-view) &rest arguments)
  (let* ((all (first arguments)) (result (select-documents view (copy-list all))))
    (unless (and (listp result) (every (lambda (n) (member n all)) result))
      (error "A view must return a list of documents from the supplied snapshot."))
    (copy-list result)))

(defun commands () (remove-if-not (lambda (e) (typep e 'command)) *registry*))
(defun views () (remove-if-not (lambda (e) (typep e 'sidebar-view)) *registry*))
(defun find-command (name)
  (or (find name (commands) :key #'identifier :test #'equal)
      (error "Unknown command: ~A" name)))

(defun find-view (name)
  (or (find name (views) :key #'identifier :test #'equal)
      (error "Unknown view: ~A" name)))

(defun load-extensions (&optional (file (uiop:getenv "HYPO_EXTENSIONS")))
  ;; Only an explicit local path is trusted. Never discover code in a notebook.
  (setf *registry*
        (when file
          (unless (uiop:absolute-pathname-p file) (error "Use an absolute extension path."))
          (let ((*registry* nil) (*package* (find-package :hypomnema.extensions))
                (*standard-output* *error-output*))
            (load file :verbose nil :print nil)
            (dolist (schema (record-types))
              (loop for (nil nil target) in (schema-fields schema)
                    when (and target (not (find-record-type target)))
                      do (error "Unknown relationship type: ~A" target)))
            (reverse *registry*)))))

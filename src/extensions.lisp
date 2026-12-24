(defpackage #:hypomnema.extensions
  (:use #:cl #:hypomnema)
  (:export #:define-command #:define-sidebar-view #:extension #:label #:identifier
           #:command #:sidebar-view #:register-extension #:execute #:select-documents
           #:invoke #:commands #:views #:load-extensions #:find-command #:find-view))

(in-package #:hypomnema.extensions)

(defclass extension ()
  ((identifier :initarg :identifier :reader identifier)
   (label :initarg :label :reader label)
   (function :initarg :function :reader implementation)))

(defclass command (extension) ())
(defclass sidebar-view (extension) ())
(defvar *registry* nil)

(defun register-extension (entry)
  (check-type entry (or command sidebar-view))
  (let ((key (identifier entry)))
    (hypomnema::single-line (label entry))
    (hypomnema::single-line key)
    (when (find key *registry* :key #'identifier :test #'equal)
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

(defgeneric invoke (extension &rest arguments))
(defgeneric execute (command book note))
(defgeneric select-documents (view notes))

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
            (reverse *registry*)))))

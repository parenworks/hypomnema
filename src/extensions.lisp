(defpackage #:hypomnema.extensions
  (:use #:cl #:hypomnema)
  (:export #:define-command #:define-sidebar-view #:extension #:label #:identifier
           #:invoke #:commands #:views #:load-extensions #:find-command))

(in-package #:hypomnema.extensions)

(defclass extension ()
  ((identifier :initarg :identifier :reader identifier)
   (label :initarg :label :reader label)
   (function :initarg :function :reader implementation)))

(defclass command (extension) ())
(defclass sidebar-view (extension) ())
(defvar *registry* nil)

(defun register (class name title function)
  (let ((key (string-downcase (symbol-name name))))
    (hypomnema::single-line title)
    (when (find key *registry* :key #'identifier :test #'equal)
      (error "Duplicate extension name: ~A" key))
    (push (make-instance class :identifier key :label title :function function) *registry*)))

(defmacro define-command (name title (book note) &body body)
  `(register 'command ',name ,title (lambda (,book ,note) ,@body)))

(defmacro define-sidebar-view (name title (notes) &body body)
  `(register 'sidebar-view ',name ,title (lambda (,notes) ,@body)))

(defgeneric invoke (extension &rest arguments))

(defmethod invoke ((command command) &rest arguments)
  (let ((result (apply (implementation command) arguments)))
    (check-type result document)
    result))

(defmethod invoke ((view sidebar-view) &rest arguments)
  (let* ((all (first arguments)) (result (funcall (implementation view) (copy-list all))))
    (unless (and (listp result) (every (lambda (n) (member n all)) result))
      (error "A view must return a list of documents from the supplied snapshot."))
    (copy-list result)))

(defun commands () (remove-if-not (lambda (e) (typep e 'command)) *registry*))
(defun views () (remove-if-not (lambda (e) (typep e 'sidebar-view)) *registry*))
(defun find-command (name)
  (or (find name (commands) :key #'identifier :test #'equal)
      (error "Unknown command: ~A" name)))

(defun load-extensions (&optional (file (uiop:getenv "HYPO_EXTENSIONS")))
  ;; Only an explicit local path is trusted. Never discover code in a notebook.
  (setf *registry*
        (when file
          (unless (uiop:absolute-pathname-p file) (error "Use an absolute extension path."))
          (let ((*registry* nil) (*package* (find-package :hypomnema.extensions))
                (*standard-output* *error-output*))
            (load file :verbose nil :print nil)
            (reverse *registry*)))))

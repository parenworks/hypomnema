(require :asdf)
(let* ((root (uiop:pathname-parent-directory-pathname
              (uiop:pathname-directory-pathname *load-truename*)))
       (parent (uiop:pathname-parent-directory-pathname root)))
  (dolist (name '("kairos/" "parsector/" "organon/" "Fluxion/"))
    (push (merge-pathnames name parent) asdf:*central-registry*))
  (push root asdf:*central-registry*))

(defun hypo-start (&optional image-p)
  ;; A saved image must not reuse the builder's random state on each launch.
  (setf *random-state* (sb-ext:seed-random-state t))
  (handler-case
      (let ((args (if image-p (cdr sb-ext:*posix-argv*) (uiop:command-line-arguments))))
        (cond ((and (equal "portal" (first args)) (= (length args) 2))
               (ql:quickload :hypomnema/web :silent t)
               (uiop:symbol-call :hypomnema.web :start-portal
                                 (uiop:symbol-call :hypomnema :open-notebook)
                                 (parse-integer (second args))))
              ((or (equal args '("web")) (equal args '("web" "--tailnet")))
               (ql:quickload :hypomnema/web :silent t)
               (uiop:symbol-call :hypomnema.web :start
                                 (uiop:symbol-call :hypomnema :open-notebook)
                                 :tailnet (second args)))
              ((and (not image-p) (equal args '("test")))
               (ql:quickload :hypomnema/tests :silent t)
               (asdf:test-system :hypomnema))
              (t (unless image-p (ql:quickload :hypomnema/cli :silent t))
                 (uiop:symbol-call :hypomnema.cli :main args))))
    (error (condition)
      (format *error-output* "~&hypo: ~A~%" condition)
      (uiop:quit 1))))

(defun build-hypo (output)
  (ql:quickload :hypomnema/cli :silent t)
  (sb-ext:save-lisp-and-die output :executable t :save-runtime-options t
                            :toplevel (lambda () (hypo-start t) (sb-ext:exit :code 0))))

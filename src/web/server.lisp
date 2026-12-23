(in-package #:hypomnema.web)

(defun asset (file)
  (asdf:system-relative-pathname :hypomnema/web (concatenate 'string "src/web/" file)))

(defun response (status body &optional (type "text/plain; charset=utf-8"))
  (list status (list :content-type type :cache-control "no-store" :referrer-policy "no-referrer"
                     :x-frame-options "DENY" :x-content-type-options "nosniff"
                     :content-security-policy "default-src 'self'; img-src 'self' data:; base-uri 'none'; frame-ancestors 'none'; form-action 'none'")
        (if (pathnamep body) body (list body))))

(defun page (app session env)
  (declare (ignore app env))
  (response 200
    (fx:render-page :title "Hypomnema" :csrf-token (fx:session-csrf-token session)
                    :head-html "<link rel='icon' href='/mark.svg'><script src='/theme.js'></script><link rel='stylesheet' href='/book.css'><script defer src='/book.js'></script>"
                    :body-html (fx:render (fx:session-component session "workspace")))
    "text/html; charset=utf-8"))

(defun random-key ()
  (ironclad:byte-array-to-hex-string (ironclad:random-data 32)))

(defun local-only (port key)
  (let* ((host (format nil "127.0.0.1:~D" port))
         (origin (format nil "http://~A" host))
         (cookie (format nil "hypo-access-~D=~A" port (random-key)))
         (js (fluxion.client:client-js-string))
         (assets '(("/book.css" "text/css" "book.css") ("/book.js" "application/javascript" "book.js")
                   ("/mark.svg" "image/svg+xml" "mark.svg")
                   ("/threads.webp" "image/webp" "threads.webp")
                   ("/space-grotesk.woff2" "font/woff2" "space-grotesk.woff2")
                   ("/manrope.woff2" "font/woff2" "manrope-normal.woff2")
                   ("/ibm-plex-mono.woff2" "font/woff2" "ibm-plex-mono.woff2"))))
    (lambda (handler)
      (lambda (env)
        (let* ((headers (getf env :headers)) (method (getf env :request-method))
               (path (getf env :path-info)) (get (eq :get method))
               (file (assoc path assets :test #'equal)))
          (cond
            ((not (and (equal "127.0.0.1" (getf env :remote-addr))
                       (equal host (gethash "host" headers))
                       (or (and get (null (gethash "origin" headers)))
                           (equal origin (gethash "origin" headers)))))
             (response 403 "Local requests only."))
            ((and get (equal path "/enter"))
             (response 200 "<!doctype html><meta charset=utf-8><title>Hypomnema</title><link rel='icon' href='data:,'><script src='/theme.js'></script><p>Opening notebook...</p><script src='/enter.js'></script>"
                       "text/html; charset=utf-8"))
            ((and get (equal path "/theme.js"))
             (response 200 (asset "theme.js") "application/javascript"))
            ((and get (equal path "/enter.js"))
             (response 200 (asset "enter.js") "application/javascript"))
            ((and (eq method :post) (equal path "/unlock") (equal key (gethash "x-hypo-key" headers)))
             (list 200 (list :cache-control "no-store" :content-type "text/plain"
                             :set-cookie (concatenate 'string cookie "; Path=/; HttpOnly; SameSite=Strict"))
                   '("Ready")))
            ((not (member cookie (uiop:split-string (or (gethash "cookie" headers) "") :separator '(#\;))
                          :key (lambda (s) (string-trim " " s)) :test #'equal))
             (response 403 "Open the private link printed by hypo web."))
            ((and get file) (response 200 (asset (third file)) (second file)))
            ((and get (equal path "/static/fluxion.js")) (response 200 js "application/javascript"))
            ((or (and get (member path '("/" "/sse") :test #'equal))
                 (and (eq method :post) (equal path "/act")))
             (funcall handler env))
            (t (response 404 "Not found."))))))))

(defun file-stamp (book)
  (let ((stat (sb-posix:stat (namestring (notebook-path book)))))
    (list (sb-posix:stat-ino stat) (sb-posix:stat-size stat) (sb-posix:stat-mtime stat))))

(defun same-revisions-p (a b)
  (or (eq a b)
      (and (= (length a) (length b))
           (every (lambda (x y) (and (= (id x) (id y)) (= (revision x) (revision y)))) a b))))

(defun publish (app snapshot)
  (let ((sessions (bt:with-lock-held ((fx:app-session-lock app))
                    (loop for s being the hash-values of (fx:app-sessions app) collect s))))
    (dolist (session sessions)
      (let ((component (fx:session-component session "workspace")))
        (when component
          (fx:with-graph ((fx:session-graph session))
            (bt:with-lock-held ((view-lock component))
              (let* ((cell (state component)) (old (fx:cell-value cell)) (notes (funcall snapshot)))
                ;; Never patch a partially filled editor. The original document
                ;; stays pinned until save (with revision check) or cancel.
                (when (and (not (view-editor old))
                           (or (not (same-revisions-p notes (view-notes old)))
                               (not (equal (today) (view-day old)))))
                  (let ((next (copy-view old)))
                    (setf (view-notes next) notes (view-day next) (today)
                          (fx:cell-value cell) next)))))))))))

(defvar *stopping* nil)

(defun start (book)
  (let* ((port (parse-integer (or (uiop:getenv "HYPO_PORT") "5230")))
         (key (random-key))
         (app (fx:make-fluxion-app :server :hunchentoot :port port :request-log nil
                                   :session-cookie-name (format nil "hypo-sid-~D" port)
                                   :max-streams 16 :reactive-scope :session :parameter-keys :string))
         (writer (bt:make-lock "Hypomnema web storage"))
         (notes (documents book)) (stamp nil))
    (check-type port (integer 1 65535))
    (fx:add-middleware app (local-only port key))
    (fx:register-component-factory app "workspace"
      (lambda ()
        (make-instance 'workspace :state (fx:make-cell (make-view :notes (bt:with-lock-held (writer) notes)))))
      :recover t)
    (fx:register-action app "/act"
      (lambda (app params)
        (declare (ignore app))
        (let ((component (fx:session-component fx:*current-session* "workspace")))
          (bt:with-lock-held ((view-lock component))
            (let ((cell (state component)))
              (setf (fx:cell-value cell)
                    (bt:with-lock-held (writer)
                      (multiple-value-bind (next saved) (transition (fx:cell-value cell) params book)
                        (when saved
                          (setf notes (cons saved (remove (id saved) notes :key #'id))
                                (view-notes next) notes))
                        next))))))
        nil))
    (setf *stopping* nil)
    (dolist (signal (list sb-unix:sigterm sb-unix:sigint))
      (sb-sys:enable-interrupt signal (lambda (&rest args) (declare (ignore args)) (setf *stopping* t))))
    (unwind-protect
         (progn
           (fx:start app #'page :address "127.0.0.1" :debug nil)
           (format t "~&Hypomnema / private local link (Ctrl+C to stop)~%http://127.0.0.1:~D/enter#~A~%" port key)
           (finish-output)
           (loop until *stopping* do
             (handler-case
                 (progn
                   (bt:with-lock-held (writer)
                     (let ((before (file-stamp book)))
                       (unless (equal before stamp)
                         (setf notes (documents book) stamp before))))
                   (publish app (lambda () (bt:with-lock-held (writer) notes))))
               (error () (write-line "Workspace refresh failed; retrying." *error-output*)))
             (sleep 1)))
      (fx:stop app))))

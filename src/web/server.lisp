(in-package #:hypomnema.web)

;; Resolve once at load time. Request threads must not ask ASDF to reload
;; a changing system definition while the workspace is serving assets.
(defparameter *web-root* (asdf:system-relative-pathname :hypomnema/web "src/web/"))

(defun asset (file)
  (merge-pathnames file *web-root*))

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

(defun tailnet-owner ()
  ;; On a trusted single-user machine, only Serve may proxy this loopback
  ;; listener. Serve strips inbound identity headers and supplies the user.
  (let ((host (uiop:getenv "HYPO_TAILNET_HOST"))
        (login (uiop:getenv "HYPO_TAILNET_LOGIN")))
    (unless (and host (cl-ppcre:scan "^[a-z0-9-]+\\.[a-z0-9-]+\\.ts\\.net(?::[1-9][0-9]{0,4})?\\z" host)
                 login (cl-ppcre:scan "^[a-zA-Z0-9._+@-]+\\z" login))
      (error "Set HYPO_TAILNET_HOST to the exact ts.net host[:port] and HYPO_TAILNET_LOGIN to one owner."))
    (values host login)))

(defun pinned-documents ()
  ;; Only the workstation operator can pin files. Never use a browser or
  ;; notebook-supplied path to read disk, even on an authenticated request.
  (let ((manifest (uiop:getenv "HYPO_WEB_DOCUMENTS")))
    (when (and manifest (probe-file manifest))
      (loop for line in (uiop:read-file-lines manifest)
            for entry = (ignore-errors
                          (cl-ppcre:register-groups-bind (digest path)
                              ("^([a-f0-9]{64})  (/[^\\r\\n]+)\\z" line)
                            (when (sb-posix:s-isreg (sb-posix:stat-mode (sb-posix:lstat path)))
                              (let ((bytes (hypomnema::file-bytes (uiop:parse-native-namestring path) 4194304)))
                                (when (equal digest (hypomnema::report-digest bytes))
                                  (list path digest (cl-base64:usb8-array-to-base64-string bytes)))))))
            if entry collect entry
            else do (write-line "Skipped missing, invalid or changed pinned document." *error-output*)))))

(defun notebook-file (path book)
  (let ((data
          (or (cl-ppcre:register-groups-bind (digest) ("^/document/([a-f0-9]{64})\\z" path)
                (third (find digest *web-documents* :key #'second :test #'equal)))
              (cl-ppcre:register-groups-bind (key rev prop)
                  ("^/attachment/([0-9]{1,18})/([0-9]{1,18})/([0-9]{1,18})\\z" path)
                (let* ((note (ignore-errors (find-note book (parse-integer key))))
                       (entry (and note (= (parse-integer rev) (revision note))
                                   (find (parse-integer prop) (properties note) :key #'third))))
                  (when (and entry (uiop:string-prefix-p "attachment/" (first entry)))
                    (second entry)))))))
    (if data (response 200 data) (response 404 "No saved copy at this revision."))))

(defun workspace-boundary (port key remote-host login book)
  (let* ((host (or remote-host (format nil "127.0.0.1:~D" port)))
         (origin (concatenate 'string (if remote-host "https://" "http://") host))
         (cookie (when key (format nil "hypo-access-~D=~A" port (random-key))))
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
                       (or (not remote-host)
                           (and (equal "https" (gethash "x-forwarded-proto" headers))
                                (not (gethash "tailscale-funnel-request" headers))
                                login (equal login (gethash "tailscale-user-login" headers))))
                       (or (and get (null (gethash "origin" headers)))
                           (equal origin (gethash "origin" headers)))))
             (response 403 "Access denied."))
            ((and key get (equal path "/enter"))
             (response 200 "<!doctype html><meta charset=utf-8><title>Hypomnema</title><link rel='icon' href='data:,'><script src='/theme.js'></script><p>Opening notebook...</p><script src='/enter.js'></script>"
                       "text/html; charset=utf-8"))
            ((and get (equal path "/theme.js"))
             (response 200 (asset "theme.js") "application/javascript"))
            ((and key get (equal path "/enter.js"))
             (response 200 (asset "enter.js") "application/javascript"))
            ((and key (eq method :post) (equal path "/unlock") (equal key (gethash "x-hypo-key" headers)))
             (list 200 (list :cache-control "no-store" :content-type "text/plain"
                             :set-cookie (concatenate 'string cookie "; Path=/; HttpOnly; SameSite=Strict"))
                   '("Ready")))
            ((not (or remote-host
                      (member cookie (uiop:split-string (or (gethash "cookie" headers) "") :separator '(#\;))
                              :key (lambda (s) (string-trim " " s)) :test #'equal)))
             (response 403 "Open the private link printed by hypo web."))
            ((and get file) (response 200 (asset (third file)) (second file)))
            ((and get (or (uiop:string-prefix-p "/document/" path)
                          (uiop:string-prefix-p "/attachment/" path)))
             (notebook-file path book))
            ((and get (equal path "/static/fluxion.js")) (response 200 js "application/javascript"))
            ((or (and get (member path '("/" "/sse") :test #'equal))
                 (and (eq method :post) (equal path "/act")))
             (let ((reply (funcall handler env)))
               (when (and remote-host (consp reply) (getf (second reply) :set-cookie))
                 (setf (getf (second reply) :set-cookie)
                       (concatenate 'string (getf (second reply) :set-cookie) "; Secure")))
               reply))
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
              (let* ((cell (state component)) (old (fx:cell-value cell)) (items (funcall snapshot))
                     (notes (first items)) (rows (second items)) (events (third items)))
                ;; Never patch a partially filled editor. The original document
                ;; stays pinned until save (with revision check) or cancel.
                (when (and (not (view-editor old))
                           (or (not (same-revisions-p notes (view-notes old)))
                               (not (same-revisions-p rows (view-records old)))
                               (not (equalp events (view-app-events old)))
                               (not (equal (today) (view-day old)))))
                  (let ((next (copy-view old)))
                    (setf (view-notes next) notes (view-records next) rows (view-day next) (today)
                          (view-app-events next) events (fx:cell-value cell) next)))))))))))

(defvar *stopping* nil)

(defun start (book &key tailnet)
  (hypomnema.extensions:load-extensions)
  (multiple-value-bind (host login) (when tailnet (tailnet-owner))
    (start-workspace book host login)))

(defun start-workspace (book host login)
  (let* ((port (parse-integer (or (uiop:getenv "HYPO_PORT") (if host "5231" "5230"))))
         (key (unless host (random-key)))
         (app (fx:make-fluxion-app :server :hunchentoot :port port :request-log nil
                                   :session-cookie-name (if host "__Host-hypomnema-sid" (format nil "hypo-sid-~D" port))
                                   :session-ttl 3600
                                   :max-streams 16 :reactive-scope :session :parameter-keys :string))
         (writer (bt:make-lock "Hypomnema web storage"))
         (notes nil) (rows nil) (events nil) (stamp nil))
    (multiple-value-setq (notes rows events) (library-snapshot book))
    (check-type port (integer 1 65535))
    (setf *web-documents* (pinned-documents))
    (fx:add-middleware app (workspace-boundary port key host login book))
    ;; Clack's default exception page logs request headers, including cookies.
    (fx:add-middleware app
      (lambda (handler)
        (lambda (env)
          (handler-case (funcall handler env)
            (error (condition)
              (format *error-output* "~&Workspace request failed (~A).~%" (type-of condition))
              (response 500 "Workspace request failed."))))))
    (fx:register-component-factory app "workspace"
      (lambda ()
        (make-instance 'workspace :state (fx:make-cell (bt:with-lock-held (writer)
                                                        (make-view :notes notes :records rows :app-events events)))))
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
                        (cond ((typep saved 'typed-record)
                               (setf rows (cons saved (remove (id saved) rows :key #'id))
                                     (view-records next) rows))
                              (saved
                               (setf notes (cons saved (remove (id saved) notes :key #'id))
                                     (view-notes next) notes)))
                        next))))))
        nil))
    (setf *stopping* nil)
    (dolist (signal (list sb-unix:sigterm sb-unix:sigint))
      (sb-sys:enable-interrupt signal (lambda (&rest args) (declare (ignore args)) (setf *stopping* t))))
    (unwind-protect
         (progn
           (fx:start app #'page :address "127.0.0.1" :debug nil)
           (if host
               (format t "~&Hypomnema / owner editing via Tailscale Serve: https://~A/~%" host)
               (format t "~&Hypomnema / private local link (Ctrl+C to stop)~%http://127.0.0.1:~D/enter#~A~%" port key))
           (finish-output)
           (loop until *stopping* do
             (handler-case
                 (progn
                   (bt:with-lock-held (writer)
                     (let ((before (file-stamp book)))
                       (unless (equal before stamp)
                        (multiple-value-setq (notes rows events) (library-snapshot book))
                        (setf stamp before))))
                  (publish app (lambda () (bt:with-lock-held (writer) (list notes rows events)))))
               (error () (write-line "Workspace refresh failed; retrying." *error-output*)))
             (sleep 1)))
      (fx:stop app))))

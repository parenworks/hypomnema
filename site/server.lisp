;;;; Public sample only. Never load the personal notebook or its web listener.
(require :asdf)
(dolist (name '("Fluxion" "kairos"))
  (let ((root (truename (or (uiop:getenv (format nil "~:@(~A~)_ROOT" name))
                            (format nil "../../~A/" name)))))
    (push root asdf:*central-registry*)
    (assert (equal root (truename (asdf:system-source-directory (string-downcase name)))))))
(dolist (system '("kairos" "fluxion/hunchentoot"))
  (if (find-package :quicklisp)
      (uiop:symbol-call :quicklisp :quickload system :silent t)
      (asdf:load-system system)))

(defpackage #:hypomnema.site
  (:use #:cl)
  (:local-nicknames (#:fx #:fluxion) (#:tx #:kairos/transactor)))
(in-package #:hypomnema.site)

(defparameter *projects* '("Riverbank survey" "Illustrated field guide" "Local history archive"))
(defparameter *schema*
  (kairos:defschema
    (:project/name :db.type/string)
    (:note/title :db.type/string)
    (:note/body :db.type/string)
    (:note/project :db.type/ref)
    (:item/note :db.type/ref)
    (:item/order :db.type/integer)
    (:item/text :db.type/string)
    (:item/done :db.type/boolean)
    (:item/day :db.type/string)))

(defun valid-day-p (day)
  (when (and (= 10 (length day)) (cl-ppcre:scan "^[0-9]{4}-[0-9]{2}-[0-9]{2}$" day))
    (let ((year (parse-integer day :end 4))
          (month (parse-integer day :start 5 :end 7))
          (date (parse-integer day :start 8)))
      (and (<= 1900 year) (<= 1 month 12) (<= 1 date 31)
           (= date (nth-value 3 (decode-universal-time
                                 (encode-universal-time 0 0 0 date month year 0) 0)))))))

(defun form-facts (fields)
  (flet ((field (key limit &optional optional)
           (let* ((raw (cdr (assoc key fields :test #'string=)))
                  (s (and (stringp raw) (string-trim '(#\Space #\Tab #\Newline #\Return) raw))))
             (unless (or (and optional (zerop (length s))) (<= 1 (length s) limit))
               (return-from form-facts nil))
             (when (plusp (length s)) s))))
    (let* ((project (field "project" 60 t))
           (project-id (position project *projects* :test #'equal))
           (facts (list (kairos:make-datom 1 :note/title (field "title" 80))
                        (kairos:make-datom 1 :note/body (field "body" 800)))))
      (when project
        (unless project-id (return-from form-facts nil))
        (push (kairos:make-datom (+ 10 project-id) :project/name project) facts)
        (push (kairos:make-datom 1 :note/project (+ 10 project-id)) facts))
      (loop for i below 6 for id from 100
            for key = (format nil "item~D" i)
            when (assoc key fields :test #'equal) do
              (let ((day (field (format nil "day~D" i) 10 t)))
                (push (kairos:make-datom id :item/note 1) facts)
                (push (kairos:make-datom id :item/order i) facts)
                (push (kairos:make-datom id :item/text (field key 100)) facts)
                (push (kairos:make-datom id :item/done (equal "on" (field (format nil "done~D" i) 2 t))) facts)
                (when day
                  (unless (valid-day-p day) (return-from form-facts nil))
                  (push (kairos:make-datom id :item/day day) facts))))
      facts)))

(defun sample-page (facts)
  ;; A complete, bounded snapshot per submission. No WAL, session or shared peer.
  (let* ((writer (tx:make-transactor :schema *schema*))
         (view (tx:transact writer facts))
         (note (tx:view-pull view 1 '(:note/title :note/body (:note/project :project/name) :item/_note)))
         (project (getf (first (getf note :note/project)) :project/name))
         (items (sort (getf note :item/_note) #'< :key (lambda (item) (getf item :item/order))))
         (agenda (stable-sort (loop for item in items
                                    when (and (getf item :item/day) (not (getf item :item/done)))
                                      collect item)
                              #'string< :key (lambda (item) (getf item :item/day)))))
    (spinneret:with-html-string
      (:p :class "label" (or project "Unfiled note"))
      (:h3 (getf note :note/title))
      (:p :class "observation" (getf note :note/body))
      (when items
        (:h4 "Checklist" (:span (format nil "~D of ~D complete" (count-if (lambda (i) (getf i :item/done)) items)
                                      (length items))))
        (:ul (dolist (item items)
               (:li :class (if (getf item :item/done) "done" "todo")
                 (getf item :item/text)))))
      (when agenda
        (:h4 "On the calendar")
        (dolist (item agenda)
          (:div :class "appointment" (:time (getf item :item/day)) (:span (getf item :item/text)))))
      (unless items
        (:p :class "hint" "Add a checklist item and choose a date to put it on the calendar.")))))

(defun preview (env)
  (let* ((length (getf env :content-length))
         (fields (when (and (integerp length) (<= 1 length 24576))
                   (ignore-errors (fluxion.server:parse-form-body env))))
         (facts (and fields (form-facts fields))))
    (if facts
        (list 200 '(:content-type "text/html; charset=utf-8" :cache-control "no-store"
                    :content-security-policy "default-src 'none'; frame-ancestors 'none'")
              (list (sample-page facts)))
        '(422 (:content-type "text/plain" :cache-control "no-store") ("Check your note and dates.")))))

(load "history.lisp")

(defun insert-html (html marker content)
  (let ((at (or (search marker html) (error "Missing ~A" marker))))
    (concatenate 'string (subseq html 0 at) content (subseq html (+ at (length marker))))))

(defparameter *home*
  (let* ((options (spinneret:with-html-string (dolist (name *projects*) (:option :value name name))))
         (html (insert-html (uiop:read-file-string "index.html") "<!-- projects -->" options)))
    (fx:render-page
     :title "Hypomnema | A local notebook for writing, research and planning"
     :head-html "<link rel='icon' href='/mark.svg'><link rel='stylesheet' href='/site.css'>
<meta name='theme-color' content='#f9f6ed'>
<meta name='description' content='Write, connect sources and schedule tasks in a notebook on your own computer. Try a sample research project in Hypomnema.'>"
     :body-html (insert-html html "<!-- timeline -->" (timeline))
     :script-path "/notebook.js")))

(defparameter *assets*
  '(("/site.css" "text/css" "site.css")
    ("/notebook.js" "application/javascript" "notebook.js")
    ("/mark.svg" "image/svg+xml" "mark.svg")
    ("/fieldbook.webp" "image/webp" "fieldbook.webp")
    ("/tides.webp" "image/webp" "tides.webp")
    ("/plan.webp" "image/webp" "plan.webp")
    ("/letter.webp" "image/webp" "letter.webp")
    ("/research.png" "image/png" "../desktop/share/research.png")
    ("/release-review.png" "image/png" "../desktop/share/release-review.png")
    ("/consultancy.png" "image/png" "../desktop/share/consultancy.png")
    ("/notebook.webp" "image/webp" "../desktop/share/notebook.webp")
    ("/notebook.png" "image/png" "../desktop/share/notebook.png")
    ("/fraunces.woff2" "font/woff2" "../src/web/fraunces-500.woff2")
    ("/italic.woff2" "font/woff2" "newsreader-italic.woff2")
    ("/manrope.woff2" "font/woff2" "../src/web/manrope-normal.woff2")
    ("/mono.woff2" "font/woff2" "../src/web/ibm-plex-mono.woff2")))

(defun routes (handler)
  (declare (ignore handler))
  (lambda (env)
    (let* ((path (getf env :path-info))
           (method (getf env :request-method))
           (asset (assoc path *assets* :test #'equal)))
      (cond
        ((and (member method '(:get :head)) asset)
         (list 200 (list :content-type (second asset)) (truename (third asset))))
        ((and (member method '(:get :head)) (equal path "/"))
         (list 200 '(:content-type "text/html; charset=utf-8" :cache-control "no-store"
                     :x-frame-options "DENY" :referrer-policy "no-referrer"
                     :content-security-policy "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
               (list *home*)))
        ((and (eq method :post) (equal path "/sample")) (preview env))
        ((and (eq method :get) (alexandria:starts-with-subseq "/history/" path)
              (member (subseq path 9) *weekdays* :test #'equal))
         (list 200 '(:content-type "text/html; charset=utf-8" :cache-control "no-store"
                     :content-security-policy "default-src 'none'; frame-ancestors 'none'")
               (list (history-page (subseq path 9)))))
        (t '(404 (:content-type "text/plain") ("Not found")))))))

(defvar *stopping* nil)
(defun main ()
  (let* ((*default-pathname-defaults* (uiop:getcwd))
         (app (fx:make-fluxion-app :server :hunchentoot
                                  :port (parse-integer (or (uiop:getenv "PORT") "5316"))
                                  :max-thread-count 64 :max-accept-count 96 :listen-backlog 96
                                  :request-log nil)))
    (fx:add-middleware app #'routes)
    (dolist (signal (list sb-unix:sigint sb-unix:sigterm))
      (sb-sys:enable-interrupt signal (lambda (&rest args) (declare (ignore args)) (setf *stopping* t))))
    (unwind-protect
         (progn (fx:start app nil :address "127.0.0.1" :debug nil)
                (loop until *stopping* do (sleep .25)))
      (fx:stop app))))

(let ((output (uiop:getenv "HYPO_SITE_BUILD")))
  (if output
      (sb-ext:save-lisp-and-die output :executable t :save-runtime-options t
                                :toplevel (lambda () (sb-ext:disable-debugger) (main) (sb-ext:exit)))
      (main)))

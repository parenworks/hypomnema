(in-package #:hypomnema)

(defun consult-letterhead ()
  (let ((path (business-file "letterhead.typ")))
    (when (uiop:file-exists-p path)
      (let ((target (truename path)))
        (unless (cl-ppcre:scan "^[A-Za-z0-9._-]+\\.typ\\z" (file-namestring target))
          (error "Choose a simple Typst letterhead filename."))
        target))))

(defun consult-typst-source (document layout letterhead)
  (with-output-to-string (out)
    (if letterhead
        (format out "#import ~S: letterhead, masthead~%" (file-namestring letterhead))
        (format out "#let letterhead(body) = { set page(paper: \"a4\", margin: 22mm); body }~%#let masthead() = {}~%"))
    ;; Only a quoted JSON string crosses into Typst. Never treat client text as markup.
    (with-standard-io-syntax
      (format out "#let draft = json(bytes(~S))~%" (json document)))
    (write-string (uiop:read-file-string layout :external-format :utf-8) out)))

(defun compile-consult-pdf (document)
  (let* ((layout (asdf:system-relative-pathname :hypomnema/core "src/consultancy.typ"))
         (letterhead (consult-letterhead))
         (root (uiop:pathname-directory-pathname (or letterhead layout)))
         (source (consult-typst-source document layout letterhead)))
    (compile-typst-pdf source root)))

(defun compile-typst-pdf (source root)
  (let* ((pdf (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0))
         (process (sb-ext:run-program "typst" '("compile" "--format" "pdf" "-" "-")
                                     :directory root :search t :wait nil :external-format :utf-8
                                     :input :stream :output :stream :error nil)))
    (unwind-protect
         (progn
           (with-open-stream (in (sb-ext:process-input process)) (write-string source in))
           (with-open-stream (out (sb-ext:process-output process))
             (loop with buffer = (make-array 65536 :element-type '(unsigned-byte 8))
                   for n = (read-sequence buffer out)
                   for start = (length pdf) while (plusp n) do
                     (when (> (+ start n) (* 32 1024 1024)) (error "Draft PDF exceeds 32 MiB."))
                     (when (> (+ start n) (array-total-size pdf))
                       (adjust-array pdf (max (+ start n) (* 2 (array-total-size pdf)))))
                     (setf (fill-pointer pdf) (+ start n))
                     (replace pdf buffer :start1 start :end2 n)))
           (sb-ext:process-wait process)
           (unless (and (eql 0 (sb-ext:process-exit-code process)) (>= (length pdf) 5)
                        (equalp (subseq pdf 0 5) #(37 80 68 70 45)))
             (error "Cannot compile the draft. Check Typst and the layout."))
           pdf)
      (sb-ext:process-close process))))

(defun consult-pdf (book key name &key basis expected)
  (let ((path (uiop:parse-native-namestring name)))
    (unless (and (not (wild-pathname-p path)) (string-equal "pdf" (pathname-type path))
                 (not (probe-file path)))
      (error "Choose a new PDF file."))
    (multiple-value-bind (document title point) (consult-snapshot book key basis expected)
      (declare (ignore title))
      (write-new-bytes path (compile-consult-pdf document))
      point)))

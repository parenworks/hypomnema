(in-package #:hypomnema)

(defun load-key (path)
  (let ((stat (sb-posix:stat (namestring path))))
    (unless (and (sb-posix:s-isreg (sb-posix:stat-mode stat))
                 (= (sb-posix:stat-uid stat) (sb-posix:getuid))
                 (zerop (logand #o077 (sb-posix:stat-mode stat)))
                 (= 32 (sb-posix:stat-size stat)))
      (error "Expected an owner-only 32-byte key file.")))
  (kairos/crypto:make-encryption-key-from-file path))

(defun open-notebook ()
  (let* ((data (or (uiop:getenv-pathname "XDG_DATA_HOME" :ensure-directory t)
                   (merge-pathnames ".local/share/" (user-homedir-pathname))))
         (file (or (uiop:getenv-pathname "HYPO_DB")
                   (merge-pathnames "hypomnema/book.log" data))))
    (unless (and (uiop:absolute-pathname-p file) (pathname-name file))
      (error "HYPO_DB must be an absolute file path."))
    (ensure-directories-exist file)
    (make-instance 'notebook :path file
                   :key (when (uiop:getenv "HYPO_KEY_FILE") (load-key (uiop:getenv "HYPO_KEY_FILE"))))))

(defun write-new-bytes (path bytes)
  (with-open-file (out path :direction :output :if-exists :error
                            :element-type '(unsigned-byte 8))
    (sb-posix:chmod (namestring path) #o600)
    (write-sequence bytes out)
    (finish-output out)
    (sb-posix:fsync (sb-sys:fd-stream-fd out))))

(defun new-key (path)
  (let ((secret (make-array 32 :element-type '(unsigned-byte 8))))
    (with-open-file (in "/dev/urandom" :element-type '(unsigned-byte 8))
      (unless (= 32 (read-sequence secret in)) (error "No system randomness.")))
    (write-new-bytes path secret)))

(defun attachments (note)
  (loop for (name) in (properties note)
        when (uiop:string-prefix-p "attachment/" name) collect (subseq name 11)))

(defun attach-file (book note file)
  (let* ((name (single-line (file-namestring file)))
         (field (concatenate 'string "attachment/" name)))
    (when (property note field) (error "This attachment already exists."))
    (unless (sb-posix:s-isreg (sb-posix:stat-mode (sb-posix:stat (namestring file))))
      (error "Choose a regular file."))
    (update-properties book note
                       (list field (cl-base64:usb8-array-to-base64-string
                                    (file-bytes file (* 4 1024 1024)))))))

(defun extract-file (note name path)
  (let ((data (property note (concatenate 'string "attachment/" name))))
    (unless data (error "Unknown attachment."))
    (write-new-bytes path (cl-base64:base64-string-to-usb8-array data))))

(defun detach-file (book note name)
  (unless (member name (attachments note) :test #'equal) (error "Unknown attachment."))
  (update-properties book note (list (concatenate 'string "attachment/" name) nil)))

(defun archive-key (book)
  (or (when (uiop:getenv "HYPO_BACKUP_KEY_FILE") (load-key (uiop:getenv "HYPO_BACKUP_KEY_FILE")))
      (notebook-key book)
      (error "Set HYPO_BACKUP_KEY_FILE to a private key made with hypo keygen.")))

(defun fresh-directory (path)
  (let ((root (uiop:ensure-directory-pathname path)))
    (sb-posix:mkdir (namestring root) #o700)
    root))

(defun export-library (book directory)
  (multiple-value-bind (notes records apps) (library-snapshot book)
    (let ((root (fresh-directory directory)))
      (when apps
        (with-open-file (out (merge-pathnames "applications.json" root) :direction :output
                             :if-exists :error :external-format :utf-8)
          (yason:encode (coerce (current-modules apps) 'vector) out)))
      (when records
        (with-open-file (out (merge-pathnames "records.json" root)
                             :direction :output :if-exists :error :external-format :utf-8)
          (yason:encode
           (loop for record in records for obj = (make-hash-table :test #'equal)
                 do (setf (gethash "id" obj) (id record) (gethash "title" obj) (title record)
                          (gethash "revision" obj) (revision record)
                          (gethash "type" obj) (record-kind record)
                          (gethash "fields" obj) (coerce (record-fields record) 'vector)
                          (gethash "links" obj) (coerce (record-links record) 'vector))
                 when (property record "consultancy/charges") do
                   (setf (gethash "charges" obj) (yason:parse (property record "consultancy/charges")))
                 when (property record "consultancy/number") do
                   (setf (gethash "number" obj) (commercial-number record))
                 when (property record "consultancy/pdf") do
                   (let ((name (format nil "edition-~D.pdf" (id record))))
                     (write-new-bytes (merge-pathnames name root) (edition-bytes record))
                     (setf (gethash "edition" obj)
                           (module-map "file" name "status" (property record "consultancy/status")
                                       "sha256" (property record "consultancy/sha256"))))
                 collect obj) out)))
      (export-documents root notes))))

(defun export-documents (root notes)
    (dolist (note notes)
      (with-open-file (out (merge-pathnames (format nil "~D.org" (id note)) root)
                           :direction :output :if-exists :error :external-format :utf-8)
        (format out "#+title: ~A~%#+hypo_id: ~D~%~A" (title note) (id note) (source note)))
      (loop for name in (attachments note) for i from 1
            do (extract-file note name (merge-pathnames (format nil "~D-~D.bin" (id note) i) root))))
    (with-open-file (out (merge-pathnames "index.json" root)
                         :direction :output :if-exists :error :external-format :utf-8)
      (yason:encode
       (loop for note in notes
             collect (let ((obj (make-hash-table :test #'equal)))
                       (setf (gethash "id" obj) (id note) (gethash "title" obj) (title note)
                             (gethash "revision" obj) (revision note)
                             (gethash "schedule" obj) (plan-text note)
                             (gethash "blocks" obj) (block-rows note)
                             (gethash "attachments" obj) (attachments note)
                             (gethash "properties" obj)
                             (loop for (name value) in (properties note)
                                   unless (uiop:string-prefix-p "attachment/" name)
                                     collect (list name value)))
                       obj)) out))
    (length notes))

(defun checked-archive (path key)
  (let* ((tx (kairos/backup:restore-from-file path :encryption-key key))
         (view (tx:transactor-db tx)))
    (unless (equalp (kairos/schema:schema-fingerprint (schema))
                    (kairos/schema:schema-fingerprint (tx:basis-schema view)))
      (error "Not a Hypomnema archive."))
    (dolist (ref (tx:view-lookup-value view :note/kind "document"))
      (materialize view (d:datom-e ref)))
    (trash-items view)
    (snapshot-items view t)
    tx))

(defun verify-archive (path key)
  (tx:db-basis (checked-archive path key)))

(defun same-history-p (left right)
  (flet ((facts (tx)
           (tx:view-scan-datoms (tx:db-history (tx:transactor-db tx)))))
    (and (= (tx:db-basis left) (tx:db-basis right))
         (let ((a (facts left)) (b (facts right)))
           (and (= (length a) (length b))
                (every (lambda (x y) (and (d:datom= x y) (equal (d:datom-v x) (d:datom-v y))))
                       a b))))))

(defun archive-in (writer directory key)
  (let* ((dir (or (uiop:directory-exists-p directory) (error "Backup directory is unavailable.")))
         (name (format nil "hypomnema-~A-b~D" (today) (tx:db-basis writer))))
    ;; A retry can reuse an existing archive only after a full verified read.
    (loop for n from 0 for path = (merge-pathnames (format nil "~A-~D.kdb" name n) dir)
          if (probe-file path)
            do (when (ignore-errors (same-history-p writer (checked-archive path key)))
                 (return path))
          else do (with-open-file (out path :direction :output :if-exists :error) (finish-output out))
                  (kairos/backup:backup-to-file writer path :encryption-key key)
                  (unless (same-history-p writer (checked-archive path key))
                    (error "Backup did not restore the complete notebook."))
                  (return path))))

(defun backup-notebook (book key &optional directory remote)
  (unless key (error "An archive key is required."))
  (unless (probe-file (notebook-path book)) (error "Notebook does not exist."))
  (let ((local (or directory (uiop:ensure-directory-pathname
                              (format nil "~A.backups/" (notebook-path book))))))
    (unless directory (ensure-directories-exist local))
    (with-store (writer view book)
      (when (zerop (tx:basis-tx-id view)) (error "Empty notebook."))
      (let ((file (archive-in writer local key)))
        (list file
              (when remote
                (unless (and (uiop:directory-exists-p remote)
                             (cl-ppcre:scan "^(cifs|smb3|nfs4?|fuse\\.gvfsd-fuse)$"
                               (uiop:run-program (list "findmnt" "-n" "-o" "FSTYPE" "-T" (namestring remote))
                                                 :output '(:string :stripped t))))
                  (error "Local backup verified at ~A. NAS is not mounted." file))
                (archive-in writer remote key)))))))

(defun restore-copy (file key destination)
  (let* ((expected (checked-archive file key))
         (path (merge-pathnames "book.log" (fresh-directory destination)))
         (copy (make-instance 'notebook :path path :key key))
         (restored (kairos/backup:restore-from-file file :wal-path path :encryption-key key)))
    (kairos/storage/wal:wal-close (tx:transactor-wal restored))
    (with-store (writer view copy)
      (unless (and (= (tx:db-basis expected) (tx:basis-tx-id view)) (same-history-p writer expected))
        (error "Reopened copy differs from archive.")))
    path))

(defun copy-without (book excluded destination)
  "Write a new current-state notebook, never change the original or its archives."
  (multiple-value-bind (all records apps) (library-snapshot book)
    (copy-snapshot book all records excluded destination apps)))

(defun copy-snapshot (book all records excluded destination &optional apps)
  (let* ((path (merge-pathnames "book.log" (uiop:ensure-directory-pathname destination)))
         (copy (make-instance 'notebook :path path :key (notebook-key book))))
    (unless (find excluded all :key #'id) (error "No such note."))
    (fresh-directory destination)
    (with-store (writer view copy)
      (unless (zerop (tx:basis-tx-id view)) (error "Destination not empty."))
      ;; Reserve the old range so dangling numeric links cannot resolve to a new note.
      (let ((high (loop for note in all maximize
                        (reduce #'max (blocks note) :key #'id :initial-value (id note)))))
        (tx:transact writer (list (d:make-datom (1+ (reduce #'max records :key #'id :initial-value high))
                                               :note/kind "reserved"))))
      (when apps
        (tx:transact writer
          (loop for event in (current-modules apps) for temp = (gensym "APPLICATION") do
            (setf (gethash "operation" event) "copy" (gethash "basis" event) (1+ (tx:db-basis writer)))
            append (list (d:make-datom temp :note/kind "application")
                         (d:make-datom temp :line/text (json event))))))
      (loop for record in records for key = (id record)
            for fields = (remove (format nil "link/document/~D" excluded)
                                 (properties record) :test #'equal :key #'first)
            do (tx:transact writer
                 (append (list (d:make-datom key :note/kind "record")
                               (d:make-datom key :note/title (title record))
                               (d:make-datom key :note/revision (1+ (tx:db-basis writer)))
                               (d:make-datom key :note/previous 0))
                         (property-changes key nil fields))))
      (loop for note in all unless (= (id note) excluded)
            do (tx:transact writer
                 (append (list (d:make-datom (id note) :note/kind "document")
                               (d:make-datom (id note) :note/title (title note))
                               (d:make-datom (id note) :note/day (or (scheduled note) ""))
                               (d:make-datom (id note) :note/revision (1+ (tx:db-basis writer)))
                               (d:make-datom (id note) :note/previous 0))
                         (loop for b in (blocks note) for i from 0
                               append (list (d:make-datom (id b) :line/note (id note))
                                            (d:make-datom (id b) :line/ordinal i)
                                            (d:make-datom (id b) :line/text (source b))))
                         (property-changes (id note) nil
                           (if (equal (property note "request/contact") (princ-to-string excluded))
                               (remove "request/contact" (properties note) :key #'first :test #'equal)
                               (properties note)))))))
    (unless (and (= (length (documents copy)) (1- (length all)))
                 (= (length (records copy)) (length records))) (error "Incomplete copy."))
    path))

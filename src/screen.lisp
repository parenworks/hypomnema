(defpackage #:hypomnema.tui
  (:use #:cl #:hypomnema)
  (:export #:run #:safe-text #:linked-source #:open-web-url))

(in-package #:hypomnema.tui)

(defclass desk ()
  ((book :initarg :book :reader book)
   (library :initform nil :accessor library)
   (notes :initform nil :accessor notes)
   (selected :initform 0 :accessor selected)
   (line :initform nil :accessor line)
   (filter-text :initform "" :accessor filter-text)
   (tab :initform 1 :accessor tab)
   (outline-p :initform nil :accessor outline-p)
   (versions :initform nil :accessor versions)
   (offset :initform 0 :accessor offset)
   (help-page :initform nil :accessor help-page)
   (message :initform "" :accessor message)))

(defun entries (desk)
  (or (versions desk) (notes desk)))

(defun current (desk)
  (nth (selected desk) (entries desk)))

(defun visible (desk)
  (when (current desk)
    (if (outline-p desk) (outline (current desk)) (blocks (current desk)))))

(defun checklist-p (note)
  (some (lambda (block) (typep block 'check-item)) (blocks note)))

(defun select-tab (desk tab &optional target)
  (let* ((all (library desk))
         (query (filter-text desk))
         (day (today))
         (rows (case tab
                 (2 (remove-if-not #'checklist-p all))
                 (3 (day-events all day))
                 (4 (hypomnema::scheduled-events all))
                 (:search (if (equal query ":recent")
                              (loop for key in (hypomnema::visits (book desk))
                                    for note = (find key all :key #'id) when note collect note)
                              (library-filter all query)))
                 (t (stable-sort (copy-list all) (lambda (a b) (and (property a "pin")
                                                                     (not (property b "pin")))))))))
    (unless (eq tab :search) (setf (filter-text desk) ""))
    (setf (tab desk) tab (notes desk) rows (versions desk) nil
          (selected desk) (or (and target (position (id target) rows :key #'id)) 0)
          (line desk) nil (outline-p desk) nil (offset desk) 0)))

(defun reload-notes (desk &optional target)
  (setf (library desk) (documents (book desk)))
  (select-tab desk (tab desk) target))

(defun jump-to (desk note &optional line)
  (reload-notes desk note)
  (unless (and (current desk) (= (id note) (id (current desk))))
    (select-tab desk 1 note))
  (setf (line desk) line))

(defun safe-text (text)
  (map 'string (lambda (c)
                 (if (member (sb-unicode:general-category c) '(:cc :cf)) #\Space c))
       text))

(defun width-of (c)
  (cond ((member (sb-unicode:general-category c) '(:mn :me)) 0)
        ((member (sb-unicode:east-asian-width c) '(:w :f)) 2)
        (t 1)))

(defun cells (text)
  (loop for c across text sum (width-of c)))

(defun fit (text width &optional tail)
  (let* ((clean (safe-text text))
         (used 0)
         (count (loop for i below (length clean)
                      for c = (char clean (if tail (- (length clean) i 1) i))
                      for w = (width-of c)
                      while (<= (+ used w) width) do (incf used w) count t)))
    (if tail (subseq clean (- (length clean) count)) (subseq clean 0 count))))

(defun pad (text width)
  (let ((part (fit text width)))
    (concatenate 'string part (make-string (- width (cells part)) :initial-element #\Space))))

(defun fmt (control &rest args)
  (apply #'format nil control args))

(defvar *colour* t)

(defun linked-source (block &optional (start 0) (end (length (source block))))
  ;; Clip before adding OSC 8 so a narrow window never truncates a control.
  (let ((text (source block)) (pos start))
    (with-output-to-string (out)
      (when (and *colour* (search "http" text :test #'char-equal))
        (dolist (run (inline-runs block text))
          (let ((from (max start (run-start run))) (to (min end (run-end run))))
            (when (and (run-url run) (< from to))
              (write-string (safe-text (subseq text pos from)) out)
              (format out "~C]8;;~A~C\\~A~C]8;;~C\\" #\Esc (run-url run) #\Esc
                      (safe-text (subseq text from to)) #\Esc #\Esc)
              (setf pos to)))))
      (write-string (safe-text (subseq text pos end)) out))))

(defun open-web-url (url)
  (unless (web-url-p url) (error "Not a web address."))
  (uiop:run-program (list "xdg-open" url) :input nil :output nil :error-output nil))

(defun paint (style text)
  (if (and *colour* style (plusp (length text)))
      (fmt "~C[~Am~A~C[0m" #\Esc
           (ecase style
             (:brand "1;38;5;234;48;5;80") (:mint "1;38;5;80")
             (:gold "1;38;5;222") (:quiet "38;5;246") (:strong "1")
             (:warn "1;38;5;210") (:focus "1;38;5;231;48;5;24") (:blue "38;5;111"))
           text #\Esc)
      text))

(defun navigation (desk width)
  (let ((labels (cond ((< width 62) '("1 All" "2 Lists" "3 Day" "4 Plan" "5 Cal"))
                      ((< width 84) '("1 Notes" "2 Lists" "3 Today" "4 Agenda" "5 Calendar" "h Log"))
                      (t '("1 Notes" "2 Checklists" "3 Today" "4 Agenda" "5 Calendar" "h History" "/ Search"))))
        (active (if (versions desk) :history (tab desk))))
    (with-output-to-string (out)
      (loop for name in labels for key in '(1 2 3 4 5 :history :search)
            for first = t then nil
            unless first do (write-string (cond ((>= width 90) "    ") ((>= width 62) "  ") (t " ")) out)
            do (write-string (cond ((and (eq key active) (not *colour*)) (string-upcase name))
                                   (t (paint (if (eq key active) :mint :quiet) name))) out)))))

(defun overview (desk width)
  (let ((all (library desk)) (note (current desk)))
    (cond ((help-page desk) "Keyboard guide")
          ((line desk) (fmt "~A   /   ~A" (if (versions desk) "READ ONLY" "NOTE") (title note)))
          ((versions desk) (fmt "HISTORY / READ ONLY    ~D revision~:P    Newest first" (length (versions desk))))
          ((eq (tab desk) :search) (fmt "FIND / ~A    ~D ~A" (filter-text desk) (length (notes desk))
                                        (if (= 1 (length (notes desk))) "match" "matches")))
          ((eql (tab desk) 4) (fmt "AGENDA   /   ~D scheduled   /   Earliest first" (length (notes desk))))
          (t (let ((due (today)))
               (fmt (if (< width 58) "~D notes   ~D lists   ~D today" "Notes ~D    Checklists ~D    Today ~D    Scheduled ~D")
                    (length all) (count-if #'checklist-p all)
                    (length (day-events all due)) (count-if #'scheduled all)))))))

(defun start-row (count selected room)
  (max 0 (min (- count room) (- selected (floor room 2)))))

(defun note-status (note width)
  (multiple-value-bind (done total) (progress note)
    (let ((full (fmt "#~D   b~D~@[   /   ~A~]~A" (id note) (revision note) (scheduled note)
                     (if (plusp total) (fmt "   /   ~D of ~D checked" done total) ""))))
      (if (<= (length full) width)
          full
          (fmt "#~D b~D~@[  ~A~]~A" (id note) (revision note) (scheduled note)
               (if (plusp total) (fmt "  ~D/~D" done total) ""))))))

(defun column-line (desk width &optional note)
  (let* ((history (versions desk))
         (date-p (or (eql (tab desk) 4) (>= width 47)))
         (items-p (or (>= width 47) (not date-p)))
         (title-width (- width 8 (if date-p 12 0) (if items-p 9 0))))
    (multiple-value-bind (done total) (when note (progress note))
      (fmt "  ~A~A~A~A"
           (pad (cond ((not note) (if history "REV" "ID"))
                      (history (fmt "b~D" (revision note))) (t (fmt "#~D" (id note)))) 6)
           (pad (if note (fmt "~A~A~A" (if (property note "pin") "^ " "")
                             (if (property note "favorite") "* " "") (title note)) "NOTE") title-width)
           (if items-p
               (pad (cond ((null note) "  CHECK") ((plusp total) (fmt "  ~D/~D" done total)) (t "")) 9)
               "")
           (if date-p (fmt "  ~A" (if note (or (scheduled note) "") "SCHEDULED")) "")))))

(defun block-style (block)
  (typecase block
    (heading :mint)
    (check-item (if (checked-p block) :quiet :blue))))

(defun preview-rows (note width room)
  ;; Only wrap what fits on the screen. Source lines and their IDs stay intact.
  (let ((rows nil) (left room))
    (flet ((emit (style text)
             (push (paint style (fit text width)) rows)
             (when (zerop (decf left)) (return-from preview-rows (nreverse rows)))))
      (emit :mint (title note))
      (emit :quiet (note-status note width))
      (emit :blue (fmt "~A  ~A  ~A" (or (property note "collection") "") (or (property note "tags") "")
                       (if (scheduled note) (subseq (plan-text note) 10) "")))
      (unless (blocks note) (emit :quiet "No text yet. Enter to write."))
      (dolist (block (blocks note))
        (let ((text (source block)))
          (loop for start = 0 then end
                for part = (fit (subseq text start (min (length text) (+ start width))) width)
                for space = (when (< (+ start (length part)) (length text))
                              (position #\Space part :from-end t))
                for end = (+ start (if (and space (> space (floor width 2))) (1+ space) (length part)))
                do (push (paint (block-style block) (linked-source block start end)) rows)
                   (when (zerop (decf left)) (return-from preview-rows (nreverse rows)))
                until (= end (length text)))))
      (nreverse rows))))

(defun empty-hint (desk)
  (case (tab desk)
    (:search "No matches. Esc clears the search.")
    (2 "No checklists. Open a note and press c.")
    (3 "Nothing scheduled for today.")
    (4 "No scheduled notes. Use s on a note.")
    (t "No notes here yet. Press n to begin.")))

(defun notebook-rows (desk width room)
  (let* ((items (entries desk)) (note (current desk))
         (side (if (and note (>= width 78)) (min 70 (floor width 2)) 0))
         (table (- width side))
         (divider (fmt " ~C " (code-char #x2502)))
         (day (today))
         (preview (when (plusp side) (preview-rows note (- side 3) room)))
         (start (start-row (length items) (selected desk) room)))
    (cons (concatenate 'string
                       (paint :gold (pad (column-line desk table) table))
                       (if preview (paint :gold (fmt "~ASELECTED   /   Enter to expand" divider)) ""))
          (loop with rest = (nthcdr start items)
                for i below room for item = (pop rest)
                for active = (and item (= (+ i start) (selected desk)))
                for text = (cond (item (column-line desk table item))
                                 ((and (null items) (zerop i)) (empty-hint desk))
                                 ((and (null (library desk)) (= i 2)) "  n   Write your first note")
                                 ((and (null (library desk)) (= i 3)) "  ?   Explore the keyboard")
                                 (t ""))
                for style = (cond (active :focus)
                                  ((and item (equal (scheduled item) day)) :mint)
                                  ((and item (checklist-p item)) :blue)
                                  ((null item) :quiet))
                do (when active (setf (char text 0) #\>))
                collect (concatenate 'string (paint style (pad text table))
                                     (if preview (paint :quiet divider) "") (or (pop preview) ""))))))

(defun line-window (block start width)
  (let* ((text (source block))
         (prefix (if (plusp start) "< " ""))
         (part (fit (subseq text start) (- width (length prefix))))
         (more (< (+ start (length part)) (length text)))
         (shown (if more (fit part (- width (length prefix) 3)) part)))
    (values (concatenate 'string prefix (linked-source block start (+ start (length shown)))
                         (if more " ->" ""))
            (+ (length prefix) (cells shown) (if more 3 0)))))

(defun page-rows (desk width room)
  (let* ((rows (visible desk)) (index (line desk))
         (start (start-row (length rows) index room))
         (gutter (max 4 (length (princ-to-string (length rows))))))
    (cons (paint :gold (fit (fmt "  ~A  ~A" (if (outline-p desk) "Outline" "SOURCE")
                                 (note-status (current desk) (- width 11))) width))
          (loop with rest = (nthcdr start rows)
                for i below room for block = (pop rest)
                for active = (= (+ start i) index)
                collect
                (cond (block
                       (let ((number (fmt "~VD  " gutter (+ start i 1))) (space (- width gutter 4)))
                         (multiple-value-bind (body used)
                             (line-window block (if active (offset desk) 0) space)
                           (if active
                               (paint :focus (fmt "~A> ~A~A" number body
                                                  (make-string (- space used) :initial-element #\Space)))
                               (fmt "~A  ~A" (paint :quiet number) (paint (block-style block) body))))))
                      ((and (null rows) (zerop i))
                       (paint :quiet (fit (cond ((outline-p desk) "  No headings. Start a line with * and a space.")
                                                ((versions desk) "  No text at this revision.")
                                                (t "  a  Add text     c  Add checklist item")) width)))
                      (t ""))))))

(defparameter *keys*
  '("NAVIGATION" "1 All notes     2 Checklists" "3 Today         4 Agenda  (g)"
    "/ Search        R Reload" "j/k or arrows   Move selection" "Enter Open      Esc Back"
    "Ctrl-P Palette  J Journal" "5 Calendar      w Week" "b Backlinks     L Follow link" "W Add web link" "/ @path or #tag for subtrees"
    "CALENDAR" "Arrows Date     d Jump to date" "n New entry     j/k Select entry"
    "r Reminder      s Schedule" "x Complete      Enter Open"
    "WRITING" "n New note      r Rename" "E Full editor   e Edit line" "a Append        c Add item" "x or Space Toggle"
    "EDITOR" "Ctrl-S Save     Ctrl-F Find" "Ctrl-Z Undo     Ctrl-Y Redo" "Shift+arrow Select  Ctrl-C/X/V"
    "Ctrl-K Delete   Ctrl-D Duplicate" "Alt+Up/Down Move line" "Tab Fold or complete [[link"
    "F5 Focus   F6 Keymap   F7 Reflow"
    "s Schedule      Blank clears date" "o Outline       Enter Jump to heading" "[ / ] Scroll a long line"
    "h History       h Return to live" "LINE EDITING" "Left/Right      Move cursor"
    "Home / End      Start / end" "Backspace       Erase left" "Delete          Erase right"
    "Ctrl-U          Clear input" "Enter Save      Esc Cancel"))

(defun help-rows (desk width room)
  (let ((start (min (help-page desk) (max 0 (- (length *keys*) room)))))
    (cons (paint :gold "  KEYBOARD   /   j/k scroll")
          (loop with rest = (nthcdr start *keys*) repeat room for text = (pop rest)
                collect (paint (if (and text (equal text (string-upcase text))) :mint nil)
                               (fit (fmt "  ~A" (or text "")) width))))))

(defun status (desk width)
  (cond ((plusp (length (message desk))) (message desk))
        ((help-page desk) "Press ? or Esc to return")
        ((not (current desk)) (empty-hint desk))
        ((line desk) (fmt "Line ~D/~D   /   ~A" (if (visible desk) (1+ (line desk)) 0)
                          (length (visible desk)) (title (current desk))))
        (t (let* ((note (current desk))
                  (name (fmt "~D/~D   ~A" (1+ (selected desk)) (length (entries desk)) (title note)))
                  (extra (fmt "   /   ~D line~:P   ~D heading~:P   /   b~D"
                              (length (blocks note)) (length (outline note)) (revision note))))
             (if (> (+ (cells name) (length extra)) width) name (concatenate 'string name extra))))))

(defun hints (desk width)
  (cond ((help-page desk) "j/k Scroll   Esc Return")
        ((versions desk) "h Latest   Enter Inspect   U Restore")
        ((line desk) (if (< width 66) "a Append   c Item   e Edit   x Check"
                         "E Editor  e Line  a Append  c Item  x Toggle  o Outline  s Date"))
        ((< width 69) "n New   / Search   Enter Open")
        (t "n New   Enter Open   E Editor   / Search   r Rename   s Date")))

(defun render (desk width height &key (colour t))
  "A complete frame without cursor control. All clipping precedes ANSI styling."
  (when (or (< width 37) (< height 11))
    (return-from render (fit "Resize to 38 x 11. q quits." width)))
  (let* ((*colour* colour) (room (- height 9))
         (rule (paint :quiet (make-string width :initial-element (code-char #x2500))))
         (header (fmt "  ~A  /  ~A~A" (if (notebook-key (book desk)) "ENCRYPTED" "LOCAL") (today)
                      (if (< width 64) "" (fmt "    Personal notebook    Kairos b~D"
                                               (if (library desk) (revision (first (library desk))) 0))))))
    (with-output-to-string (out)
      (write-string (paint :brand " HYPOMNEMA ") out)
      (write-line (paint :quiet (fit header (- width 11))) out)
      (write-line (navigation desk width) out)
      (write-line (paint :strong (fit (overview desk width) width)) out)
      (write-line rule out)
      (dolist (row (cond ((help-page desk) (help-rows desk width room))
                         ((line desk) (page-rows desk width room))
                         (t (notebook-rows desk width room))))
        (write-line row out))
      (write-line rule out)
      (write-line (paint (if (plusp (length (message desk))) :warn :gold)
                         (fit (status desk width) width)) out)
      (write-line (paint :mint (fit (hints desk width) width)) out)
      (write-string (paint :quiet (if (< width 62) "j/k Move  Esc Back  ? Help  q Quit"
                                      "j/k Move   ^P Palette   Esc Back   R Reload   ? Help   q Quit")) out))))

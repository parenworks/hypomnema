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
   (projection :initform nil :accessor projection)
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

(defun wrap-parts (text width)
  (loop for start = 0 then end
        for clipped = (fit (subseq text start (min (length text) (+ start width))) width)
        for edge = (+ start (length clipped))
        for space = (when (< edge (length text)) (position #\Space clipped :from-end t))
        for end = (if (and space (> space 0)) (+ start space 1) edge)
        collect (list start end (subseq text start end))
        until (= end (length text))))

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

(defun reader-rows (desk)
  ;; Notes are immutable. Keep the parsed projection across cursor moves,
  ;; but resolve links again when the library or selected revision changes.
  (let ((cache (projection desk)) (note (current desk)) (all (library desk)))
    (unless (and (eq (first cache) note) (eq (second cache) all))
      (setf (projection desk)
            (list note all (hypomnema.presentation:presentation-blocks (blocks note) all))))
    (third (projection desk))))

(defun display-text (runs)
  (with-output-to-string (out)
    (loop for run across runs do (write-string (gethash "text" run) out))))

(defun styled-fragment (run text)
  (let ((kind (gethash "kind" run)) (marks (gethash "marks" run "")))
    (flet ((style (on off)
             (setf text (fmt "~C[~Dm~A~C[~Dm" #\Esc on text #\Esc off))))
      (when (find #\* marks) (style 1 22))
      (when (find #\/ marks) (style 3 23))
      (when (find #\+ marks) (style 9 29))
      (cond ((equal kind "code") (style 7 27))
            ((equal kind "link")
             (setf text (fmt "~C]8;;~A~C\\~A~C]8;;~C\\" #\Esc (gethash "url" run) #\Esc text #\Esc #\Esc)))
            ((member kind '("wiki" "file") :test #'equal) (style 4 24))))
    text))

(defun display-range (runs text start end)
  ;; Offsets now refer to labels, not the often much longer Org spelling.
  ;; Bracket each visible fragment independently, including wrapped cells.
  (let ((pos start))
    (with-output-to-string (out)
      (when *colour*
        (loop with at = 0 for run across runs
              for next = (+ at (length (gethash "text" run)))
              for from = (max at start) for to = (min next end)
              while (< at end)
              when (< from to) do
                (write-string text out :start pos :end from)
                (write-string (styled-fragment run (subseq text from to)) out)
                (setf pos to)
              do (setf at next)))
      (write-string text out :start pos :end end))))

(defun wrapped-text (runs text width &optional padded)
  (loop for (start end part) in (wrap-parts text width)
        for body = (display-range runs text start end)
        collect (if padded (fmt "~A~A" body (make-string (- width (cells part)) :initial-element #\Space))
                     body)))

(defun table-widths (weights width)
  ;; Reserve a minimum per column before distributing the rest by weight.
  (let* ((n (length weights)) (remaining (- width 1 (* n 3)))
         (total (reduce #'+ weights)))
    (when (and (plusp n) (>= remaining (* n 3)))
      (let ((minimum (min 12 (floor remaining n))))
        (decf remaining (* n minimum))
        (loop for weight across weights for extra = (round (* remaining weight) total)
              do (decf remaining extra) (decf total weight)
              collect (+ minimum extra))))))

(defun table-lines (row width)
  (let* ((cells (gethash "cells" row))
         (widths (table-widths (or (gethash "columns" row) (gethash "ruleColumns" row)) width)))
    (cond
      ((gethash "tableRule" row)
       (list (if widths
                 (fmt "+~{~A+~}" (loop for w in widths collect (make-string (+ 2 w) :initial-element #\-)))
                 (make-string width :initial-element #\-))))
      ((null widths)
       ;; Too many columns for this terminal. Stack them rather than lose data.
       (loop for cell across cells for i from 1 for prefix = (fmt "~D: " i)
             append (loop for line in (wrapped-text cell (safe-text (display-text cell)) (- width (length prefix)))
                          for first = t then nil collect (fmt "~A~A" (if first prefix (pad "" (length prefix))) line))))
      (t
       (let ((columns (loop for w in widths for i from 0
                            for runs = (if (< i (length cells)) (aref cells i) #())
                            collect (wrapped-text runs (safe-text (display-text runs)) w t))))
         (loop while (some #'identity columns)
               collect (fmt "|~{ ~A |~}" (loop for tail on columns for w in widths
                                               collect (or (pop (car tail)) (pad "" w))))))))))

(defun row-style (row block)
  (cond ((gethash "tableHeader" row) :gold)
        ((gethash "tableRule" row) :quiet)
        (t (block-style block))))

(defun reader-text (row)
  (let ((runs (gethash "runs" row)))
    (safe-text (concatenate 'string (gethash "prefix" row)
                            (if runs (display-text runs) (gethash "text" row))))))

(defun row-lines (row width &optional offset)
  (when (or (gethash "cells" row) (gethash "tableRule" row))
    (return-from row-lines (table-lines row width)))
  (let* ((runs (gethash "runs" row #()))
         (prefix (gethash "prefix" row))
         (text (reader-text row)))
    (when (plusp (length prefix))
      (setf runs (concatenate 'vector (vector (hypomnema.presentation:object "text" prefix)) runs)))
    (unless offset (return-from row-lines (wrapped-text runs text width)))
    (let* ((start (min offset (max 0 (1- (length text)))))
           (left (if (plusp start) "< " ""))
           (room (- width (length left)))
           (part (fit (subseq text start) room))
           (more (< (+ start (length part)) (length text)))
           (shown (if more (fit part (- room 3)) part)))
      (list (fmt "~A~A~A" left (display-range runs text start (+ start (length shown)))
                 (if more " ->" ""))))))

(defun preview-rows (desk width room)
  (let ((note (current desk)) (rows nil) (left room))
    (flet ((emit (style text)
             (push (paint style (fit text width)) rows)
             (when (zerop (decf left)) (return-from preview-rows (nreverse rows)))))
      (emit :mint (title note))
      (emit :quiet (note-status note width))
      (emit :blue (fmt "~A  ~A  ~A" (or (property note "collection") "") (or (property note "tags") "")
                       (if (scheduled note) (subseq (plan-text note) 10) "")))
      (unless (blocks note) (emit :quiet "No text yet. Enter to write."))
      (loop for block in (blocks note) for row across (reader-rows desk) do
        (dolist (part (row-lines row width))
          (push (paint (row-style row block) part) rows)
          (when (zerop (decf left)) (return-from preview-rows (nreverse rows)))))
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
         (preview (when (plusp side) (preview-rows desk (- side 3) room)))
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

(defun page-rows (desk width room)
  (let* ((blocks (visible desk)) (index (line desk))
         (rows (unless (outline-p desk) (reader-rows desk)))
         (gutter (max 4 (length (princ-to-string (length blocks)))))
         (space (- width gutter 4))
         (before nil) (after nil) (active nil))
    ;; Navigation is by source block, but a table row can occupy several
    ;; terminal lines. Keep the selection visible even at the viewport edges.
    (loop for i from (max 0 (- index room)) below (+ index room)
          for block in (nthcdr (max 0 (- index room)) blocks)
          for row = (if rows (aref rows i) (hypomnema.presentation:block-data block (library desk)))
          for parts = (row-lines row space (if (= i index) (offset desk) 0))
          for number = (fmt "~VD  " gutter (1+ i)) do
            (loop for body in parts for first = t then nil
                  for label = (if first number (pad "" (+ gutter 2)))
                  for text = (if (= i index)
                                 (paint :focus (fmt "~A> ~A" label body))
                                 (fmt "~A  ~A" (paint :quiet label) (paint (row-style row block) body)))
                  do (cond ((< i index) (push text before))
                           ((= i index) (push text active))
                           (t (push text after)))))
    (when (null blocks)
      (push (paint :quiet (fit (cond ((outline-p desk) "  No headings. Start a line with * and a space.")
                                     ((versions desk) "  No text at this revision.")
                                     (t "  a  Add text     c  Add checklist item")) width)) active))
    (let* ((free (- room (length active)))
           (above (min (length before) (max 0 (ceiling free 2) (- free (length after)))))
           (skip (min (offset desk) (max 0 (- free))))
           (lines (nconc (nreverse (subseq before 0 above))
                         (nthcdr skip (nreverse active)) (nreverse after))))
      (cons (paint :gold (fit (fmt "  ~A  ~A" (if (outline-p desk) "Outline" "READER")
                                 (note-status (current desk) (- width 11))) width))
            (loop repeat room collect (or (pop lines) ""))))))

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
    "s Schedule      Blank clears date" "o Outline       Enter Jump to heading" "[ / ] Scroll long line or table row"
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
        ((line desk) (if (< width 66) "a Append   c Item   e Edit   L Links"
                         "E Editor  e Line  a Append  c Item  x Toggle  o Outline  L Links"))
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

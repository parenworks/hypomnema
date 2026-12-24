;; Opt in via HYPO_EXTENSIONS with this file's absolute path.
(asdf:load-asd (merge-pathnames "hypomnema-fieldwork.asd" *load-truename*))
(asdf:load-system "hypomnema-fieldwork" :verbose nil)

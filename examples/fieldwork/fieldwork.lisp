(defpackage #:hypomnema-fieldwork
  (:use #:cl)
  (:import-from #:hypomnema #:define-module))

(in-package #:hypomnema-fieldwork)

(define-module "fieldwork" "Field observations" 1 "assets"
  ("station" "proposed installed retired" "!site:@site coordinates due:date")
  ("reading" "draft checked filed" "!station:@station !depth:quantity observed:date"
   "{title} at {station}: {depth}" "checked:station=installed filed:observed"))

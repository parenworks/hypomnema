(asdf:defsystem "hypomnema"
  :description "Hypomnema personal notebook"
  :author "Glenn Thompson"
  :license "AGPL-3.0-or-later"
  :version "0.2.0"
  :depends-on ("hypomnema/core")
  :in-order-to ((test-op (test-op "hypomnema/tests"))))

(asdf:defsystem "hypomnema/core"
  :depends-on ("kairos" "organon" "cl-ppcre" "yason" "babel" "cl-base64" "sb-posix" "alexandria" "ironclad")
  :serial t
  :components ((:file "src/model") (:file "src/inline") (:file "src/store") (:file "src/revisions")
               (:file "src/development") (:file "src/library") (:file "src/calendar") (:file "src/pipeline") (:file "src/ical")
               (:file "src/extensions") (:file "src/modules") (:file "src/catalogue")
               (:file "src/records") (:file "src/projects")
               (:file "src/requests") (:file "src/reports") (:file "src/sharing")
               (:file "src/applications") (:file "src/system-map") (:file "src/builds")
               (:file "src/specialists") (:file "src/billing") (:file "src/consultancy") (:file "src/forecast")
               (:file "src/capacity") (:file "src/portfolio") (:file "src/finance") (:file "src/protection")
               (:file "src/consult-pdf") (:file "src/editions") (:file "src/references") (:file "src/research")
               (:file "src/dashboard") (:file "src/review") (:file "src/publishing")
               (:file "src/correspondence") (:static-file "src/mail_decode.py")
               (:file "src/presentation")
               (:static-file "src/report.typ")
               (:static-file "src/consultancy.typ") (:static-file "src/manuscript.typ")))

(asdf:defsystem "hypomnema/tui"
  :depends-on ("hypomnema/core" "sb-posix")
  :serial t
  :components ((:file "src/screen") (:file "src/terminal") (:file "src/editor")
               (:file "src/planner") (:file "src/palette")))

(asdf:defsystem "hypomnema/cli"
  :depends-on ("hypomnema/tui" "plump" "ironclad")
  :serial t
  :components ((:file "src/desktop") (:file "src/migration") (:file "src/cli")))

(asdf:defsystem "hypomnema/web"
  :depends-on ("hypomnema/core" "fluxion/hunchentoot" "fluxion/client"
               "spinneret" "ironclad" "bordeaux-threads")
  :serial t
  :components ((:file "src/web/workspace") (:file "src/web/render")
               (:file "src/web/planner") (:file "src/web/server") (:file "src/web/portal")))

(asdf:defsystem "hypomnema/tests"
  :depends-on ("hypomnema/tui" "fiveam")
  :serial t
  :components ((:file "tests/core") (:file "tests/screen"))
  :perform (test-op (op system)
             (unless (uiop:symbol-call :fiveam :run! :hypomnema)
               (error "Hypomnema tests failed."))))

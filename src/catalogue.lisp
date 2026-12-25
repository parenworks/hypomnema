(in-package #:hypomnema)

(setf *module-catalogue* nil)

;; Each entity specifies its ordered stages, typed form and optional report line.
(define-module "development" "Development" 2 ""
  ("repository" "planned active verified archived" "branch commit upstream ahead:integer behind:integer dirty:boolean tests installed deployed next due:date project:@project depends:@repository"
   "{title} / {branch} / {commit} / {tests} / {next}")
  ("component" "design build test released" "repository:@repository version depends:@component")
  ("release" "planned testing approved published" "!version !repository:@repository tests notes due:date work:@work-item")
  ("deployment" "planned staged live retired" "!release:@release !environment build verified:date"
   "{title} / {environment} / {build}" "live:verified live:release=published")
  ("defect" "reported reproduced fixed verified" "repository:@repository severity reproduction resolution due:date")
  ("session" "open paused complete" "repository:@repository source decision next minutes:minutes due:date work:@work-item")
  ("technical-debt" "identified planned resolved" "repository:@repository impact next due:date"))

(define-module "library" "Personal library" 2 ""
  ("author" "identified verified" "institution identifier")
  ("book" "queued reading finished" "author:@author isbn edition pages:integer page:integer shelf due:date authors year:integer publisher url doi")
  ("loan" "planned lent returned" "!book:@book !borrower date:date due:date"))

(define-module "research" "Research" 2 "library"
  ("publication" "unread reading annotated reviewed" "authors author:@author year:integer doi journal abstract relevance due:date url publisher volume issue pages genre"
   "{authors} ({year}). {title}. {journal}. {doi}")
  ("question" "open investigating answered" "hypothesis project:@project next due:date")
  ("claim" "proposed assessed concluded" "question:@question supports:@publication contradicts:@publication qualifies:@publication book:@book confidence conclusion due:date contrary-book:@book qualifying-book:@book experiment:@experiment")
  ("quotation" "captured checked cited" "!excerpt !page source:@publication book:@book claim:@claim")
  ("dataset" "collected checked archived" "source licence location")
  ("experiment" "designed running analysed complete" "question:@question method dataset:@dataset result claim:@claim due:date")
  ("bibliography" "draft reviewed released" "includes:@publication book:@book project:@project"))

(define-module "career" "Career" 1 ""
  ("cv" "draft reviewed ready" "focus version language experience:@experience")
  ("experience" "draft checked published" "employer start:date end:date skills results")
  ("application" "research verified applied interview offer closed" "organisation contact source cv:@cv salary:money eligibility next due:date")
  ("interview" "planned prepared attended followed-up" "!application:@application questions notes outcome due:date"))

(define-module "time" "Time and expenses" 1 ""
  ("time-entry" "draft submitted billed" "!minutes:minutes !date:date project:@project rate:money activity")
  ("expense" "draft submitted reimbursed" "!amount:money date:date project:@project receipt"))
(define-module "contracts" "Contracts" 1 ""
  ("contract" "draft agreed active expired" "!party value:money signed:date due:date terms")
  ("obligation" "open fulfilled confirmed" "!contract:@contract responsible due:date")
  ("variation" "proposed approved executed" "!contract:@contract impact:money due:date"))
(define-module "consultancy" "Consultancy" 3 "contracts time"
  ("proposal" "discovery drafted sent accepted" "!client scope fee:money assumptions due:date probability:integer exclusions acceptance terms billing rate:money day-minutes:minutes units:integer card:@rate-card withdrawn:boolean next")
  ("engagement" "planned active delivered accepted closed" "client proposal:@proposal contract:@contract project:@project fee:money next due:date billing rate:money day-minutes:minutes periods:integer time:@time-entry expense:@expense scope assumptions exclusions acceptance terms start:date units:integer")
  ("deliverable" "planned drafted submitted accepted" "!engagement:@engagement criteria due:date work:@work-item")
  ("invoice" "draft issued paid" "!amount:money engagement:@engagement time:@time-entry expense:@expense reference due:date description terms"
   "{title} / Invoice {reference} / {amount} / due {due}")
  ("payment" "received reconciled" "!amount:money !invoice:@invoice date:date")
  ("rate-card" "draft active retired" "!billing !rate:money client start:date due:date day-minutes:minutes terms"
   "{title} / {client} / {billing} / {rate}"))

(define-module "writing" "Writing and publishing" 2 "library"
  ("manuscript" "outline draft editing proof published" "author:@author audience target:integer due:date project:@project edition")
  ("chapter" "outline drafting editing complete" "!manuscript:@manuscript position:integer words:integer due:date")
  ("submission" "planned submitted accepted published" "!manuscript:@manuscript publisher due:date sent:date decision reference basis:integer"))
(define-module "infrastructure" "Infrastructure" 1 ""
  ("host" "planned provisioned active retired" "location platform provider owner due:date")
  ("service" "planned staged running retired" "host:@host depends:@service version owner runbook next due:date")
  ("domain" "planned registered retired" "provider service:@service due:date"))
(define-module "operations" "Operations and runbooks" 1 "infrastructure"
  ("runbook" "draft tested approved" "service:@service procedure rollback due:date")
  ("maintenance-window" "planned confirmed completed" "runbook:@runbook service:@service minutes:minutes due:date"))
(define-module "incidents" "Incident management" 1 "infrastructure"
  ("incident" "reported investigating resolved reviewed" "service:@service impact cause resolution next due:date"))
(define-module "releases" "Release management" 1 "development infrastructure"
  ("rollout" "planned staged verified live" "!release:@release !service:@service rollback due:date"))
(define-module "architecture" "System architecture" 1 "development"
  ("architecture-decision" "proposed accepted superseded" "component:@component rationale alternatives reference due:date")
  ("interface" "draft reviewed stable deprecated" "provider:@component consumer:@component protocol"))
(define-module "hardware" "Hardware inventory" 1 "infrastructure"
  ("device" "ordered installed retired" "host:@host model serial firmware warranty:date due:date"))
(define-module "recovery" "Backup and recovery" 1 "infrastructure"
  ("recovery-test" "planned restored verified" "service:@service destination result minutes:minutes due:date"))

(define-module "documents" "Document control" 1 ""
  ("controlled-document" "draft review approved distributed superseded" "!reference !version owner distribution due:date"
   "{reference} / {title} / revision {version} / {state}"))
(define-module "assets" "Asset register" 1 ""
  ("site" "planned operating retired" "customer address location")
  ("asset" "ordered commissioned operating retired" "site:@site parent:@asset serial manufacturer model cost:money due:date"))
(define-module "facilities" "Facilities" 1 "assets contracts"
  ("building" "planned open closed" "!site:@site area:quantity contract:@contract")
  ("space" "available occupied released" "building:@building asset:@asset area:quantity"))
(define-module "maintenance" "Maintenance" 1 "assets"
  ("work-order" "requested scheduled underway checked closed" "!asset:@asset technician procedure minutes:minutes cost:money due:date"))
(define-module "calibration" "Calibration" 1 "assets"
  ("calibration" "scheduled performed verified" "!instrument:@asset standard reading:quantity tolerance:quantity certificate due:date"))
(define-module "training" "Training and competence" 1 ""
  ("qualification" "planned assessed authorised expired" "!holder:@person issuer scope evidence due:date"))
(define-module "quality" "Quality management" 1 "documents"
  ("audit" "planned active reviewed closed" "procedure:@controlled-document auditor due:date")
  ("nonconformity" "open investigated corrected verified" "audit:@audit requirement cause corrective-action owner due:date"))
(define-module "inspections" "Inspections" 1 "assets documents training"
  ("inspection" "requested reviewed scheduled onsite technical-review approved released closed" "!reference site:@site asset:@asset inspector:@person qualification:@qualification method report:@controlled-document due:date"
   "{reference} / {title} / {state}" "scheduled:site onsite:inspector technical-review:method approved:report=approved released:report=distributed")
  ("finding" "open assigned corrected verified" "!inspection:@inspection requirement evidence severity action responsible due:date"
   "{title} / {severity} / {action} / {state}" "assigned:responsible corrected:action verified:evidence")
  ("certificate" "draft reviewed issued expired" "!inspection:@inspection !reference due:date"
   "{reference} / {title} / {state}" "issued:inspection=released"))
(define-module "procurement" "Procurement" 1 ""
  ("requisition" "requested quoted approved ordered received" "supplier amount:money quantity:quantity project:@project due:date"))
(define-module "inventory" "Inventory and stores" 1 "procurement"
  ("stock-item" "listed stocked retired" "sku location balance:quantity reorder:quantity order:@requisition"))
(define-module "requirements" "Requirements" 1 ""
  ("requirement" "proposed agreed implemented verified" "project:@project criteria test evidence due:date"))
(define-module "engineering" "Engineering design" 1 "requirements documents"
  ("design" "concept calculated reviewed issued" "requirement:@requirement drawing:@controlled-document value:quantity due:date"))
(define-module "laboratory" "Laboratory register" 1 "calibration"
  ("sample" "received recorded reviewed archived" "!reference origin result:quantity calibration:@calibration due:date"))
(define-module "controls" "Project controls" 1 ""
  ("baseline" "draft approved measured closed" "project:@project budget:money actual:money earned:money due:date"))
(define-module "changes" "Change management" 1 ""
  ("change" "proposed assessed approved implemented verified" "project:@project approval:@work-item impact cost:money due:date"
   "{title} / {state} / authorisation {approval}" "approved:approval=approved"))
(define-module "risk" "Risk management" 1 ""
  ("risk" "identified evaluated mitigated monitored closed" "probability:integer impact:integer control project:@project due:date"))
(define-module "safety" "Safety management" 1 "risk"
  ("hazard" "reported assessed controlled reviewed" "risk:@risk location action owner due:date"))
(define-module "business" "Business development" 1 ""
  ("campaign" "planned active reviewed closed" "market partner budget:money leads:integer next due:date"))
(define-module "meetings" "Meetings" 1 ""
  ("meeting" "planned held recorded closed" "project:@project attendee:@person agenda decisions next due:date"))

(define-module "learning" "Learning" 1 ""
  ("course" "planned studying assessed complete" "provider hours:integer due:date")
  ("lesson" "queued learning reviewed mastered" "course:@course exercise due:date"))
(define-module "ideas" "Ideas and inventions" 1 ""
  ("idea" "captured assessed prototyped reviewed" "hypothesis feasibility next due:date"))
(define-module "archive" "Personal archive" 1 ""
  ("archive-item" "received indexed retained reviewed" "origin date:date reference retention due:date"))
(define-module "decisions" "Decision journal" 1 ""
  ("decision" "open decided reviewed" "alternatives assumptions expected outcome due:date"))
(define-module "genealogy" "Genealogy" 1 ""
  ("relative" "recorded verified" "parent:@relative birth:date death:date birthplace source"))
(define-module "atlas" "Knowledge atlas" 1 ""
  ("concept" "proposed defined reviewed" "definition broader:@concept related:@concept evidence"))
(define-module "household" "Household" 1 ""
  ("appliance" "ordered installed retired" "model serial warranty:date room due:date")
  ("chore" "planned started complete" "appliance:@appliance frequency due:date"))
(define-module "shopping" "Shopping and supplies" 1 ""
  ("product" "needed bought used" "supplier quantity:quantity price:money category due:date"))
(define-module "finance" "Personal finance" 3 ""
  ("cash-scenario" "draft reviewed archived" "start:date reserves:money monthly:money setup:money rate:money days:integer months:integer lag:integer business:money buffer:money provision:integer bill-months:integer day-minutes:minutes person:@person savings:@account cost:@budget income:@income-stream actual:@transaction")
  ("account" "open reconciled closed" "currency provider opening:money")
  ("transaction" "planned posted reconciled" "!amount:money account:@account category due:date")
  ("budget" "draft active closed" "category amount:money due:date scope cadence end:date")
  ("income-stream" "draft active closed" "category !amount:money start:date end:date lag:integer days:integer"))
(define-module "travel" "Travel" 1 ""
  ("trip" "planned booked travelling complete" "destination departure:date due:date budget:money")
  ("reservation" "planned confirmed used" "trip:@trip location cost:money due:date"))
(define-module "vehicles" "Vehicles" 1 ""
  ("vehicle" "acquired active sold" "registration model mileage:quantity insurance:date due:date")
  ("service-visit" "planned completed paid" "vehicle:@vehicle mileage:quantity cost:money due:date"))
(define-module "health" "Personal health" 1 ""
  ("appointment" "planned attended reviewed" "provider purpose next due:date")
  ("observation" "recorded reviewed" "date:date measurement:quantity notes"))
(define-module "meals" "Meals and recipes" 1 "shopping"
  ("recipe" "planned tried favourite" "ingredient:@product servings:integer minutes:minutes instructions due:date"))
(define-module "goals" "Goals and habits" 1 ""
  ("goal" "planned active reviewed reached" "target:quantity progress:quantity frequency next due:date"))
(define-module "journal" "Personal journal" 1 ""
  ("milestone" "captured reflected archived" "date:date location reflection related:@milestone"))
(define-module "music" "Music" 1 ""
  ("composition" "sketch arranged recorded performed" "key tempo:integer instruments duration:minutes due:date"))
(define-module "photography" "Photography" 1 ""
  ("shoot" "planned captured edited published" "location equipment rights due:date"))
(define-module "media" "Film and media" 1 ""
  ("scene" "script storyboard shot edited released" "sequence:integer location cast minutes:minutes due:date"))
(define-module "collections" "Collections" 1 ""
  ("collectible" "wanted acquired catalogued transferred" "provenance acquired:date value:money location"))
(define-module "history" "Historical research" 1 ""
  ("historical-event" "recorded sourced verified" "date:date place source alternative related:@historical-event"))
(define-module "geography" "Geographical research" 1 ""
  ("location" "identified visited surveyed" "coordinates region parent:@location due:date"))
(define-module "languages" "Language learning" 1 ""
  ("vocabulary" "new learning reviewed mastered" "language translation example due:date"))

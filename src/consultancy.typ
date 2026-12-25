// The host supplies the letterhead and a dictionary of client-facing strings.
#show: letterhead
#let proof = not ("clientCopy" in draft)
#set document(title: (if proof { "Draft " } else { "" }) + draft.label)
#let ink = rgb("#152633")
#let sea = rgb("#087f78")
#let grey = rgb("#506271")
#let rule = rgb("#d4dedf")
#set page(background: context {
  if proof and counter(page).get().first() > 1 {
    align(left + horizon, rotate(-90deg, text(size: 9pt, weight: "bold", fill: grey, "DRAFT")))
  }
})
#set text(font: ("Liberation Sans", "Libertinus Serif"), size: 10.5pt, fill: ink)
#set par(justify: false, leading: 0.68em)
#masthead()
#let fields = draft.fields
#let field(name) = fields.find(pair => pair.first() == name).at(1)
#let small(s) = text(size: 8pt, weight: "bold", fill: grey, tracking: 0.6pt, upper(s))
#let section(name) = block(above: 15pt, below: 4pt, sticky: true)[
  #text(size: 12pt, weight: "bold", fill: sea, name)
]
#grid(columns: (1fr, auto), align: horizon,
  text(size: 24pt, weight: "bold", fill: sea, draft.label),
  if proof {
    box(fill: rgb("#fff0cc"), inset: (x: 9pt, y: 5pt), radius: 3pt,
        text(size: 9pt, fill: rgb("#824600"), weight: "bold", "DRAFT"))
  } else { small(field("Reference")) })
#v(8pt)
#block(width: 100%, fill: rgb("#f1f6f6"), radius: 4pt, inset: 11pt)[
  #grid(columns: (1fr, auto), gutter: 5pt,
    small("Prepared for"), small("As of"),
    text(weight: "bold", field("Client")), draft.date)
]
#v(5pt)
#text(size: 15pt, weight: "bold", field("Subject"))
#v(5pt)
#for pair in fields.slice(2) {
  let (key, value) = pair
  if key == "Billing" { section("Commercial terms") }
  if key == "Deliverable" { section("Deliverable") }
  if key in ("Estimated fee", "Fee", "Invoice total") {
    if "charges" in draft {
      table(columns: (1.5fr, 0.7fr, 1fr, 1fr), stroke: none,
        fill: (_, y) => if calc.even(y) { rgb("#f1f6f6") },
        align: (left, right, right, right), inset: 6pt,
        table.header(..("Description", "Qty", "Unit price", "Amount").map(small)),
        ..draft.charges.lines.flatten())
      for entry in draft.charges.summary {
        grid(columns: (1fr, auto), text(fill: grey, entry.first()), entry.last())
        v(3pt)
      }
    }
    block(width: 100%, fill: sea, inset: 10pt, radius: 3pt)[
      #set text(weight: "bold", size: 12pt, fill: white)
      #grid(columns: (1fr, auto), key, value)
    ]
  } else {
    block(width: 100%, above: 0pt, below: 0pt, inset: (y: 7pt), stroke: (bottom: 0.5pt + rule))[
      #grid(columns: (35mm, 1fr), column-gutter: 6pt,
        text(weight: "bold", fill: grey, if key == "Deliverable" { "Name" } else { key }), value)
    ]
  }
}
#v(14pt)
#if proof { text(size: 9pt, fill: grey)[Draft for review. Not issued or signed.] }

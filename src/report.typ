// All notebook values are data, never Typst expressions.
#show: letterhead
#let report = draft.report
#let spec = report.definition
#let brief = spec.layout == "brief"
#let branded = spec.layout == "letterhead"
#let standalone = branded and spec.sections.len() == 0
#let sea = rgb("#006960")
#let ink = rgb("#172d3d")
#let muted = rgb("#516676")
#let wash = rgb("#eff5f4")
#set document(title: spec.title)
#set text(font: ("Liberation Sans", "Libertinus Serif"), size: if brief { 9pt } else { 10pt }, fill: ink) if not branded
#set page(footer: context [
  #line(length: 100%, stroke: .5pt + muted)
  #text(size: 8pt, fill: muted)[#draft.reference / #upper(spec.audience) / #report.template.slice(0, 16)]
  #h(1fr) #counter(page).display("1 / 1", both: true)
]) if not branded
#let label(s) = text(size: 8pt, weight: "bold", fill: sea, upper(s))
#masthead()
#if standalone {
  let source = report.sources.first()
  label(source.briefing.title)
  h(1fr)
  text(size: 9pt, fill: muted, source.day + "    /    " + draft.reference)
} else {
  label(draft.reference + "    /    " + spec.audience + "    /    " + spec.filter)
}
#v(4pt)
#text(size: if brief { 18pt } else { 24pt }, weight: "bold", fill: ink, spec.title)
#if standalone { v(15pt) }
#if spec.scope != 0 and not standalone [ #label("Scope " + str(spec.scope)) ]
#for source in report.sources {
  if not standalone {
    block(sticky: true, above: 14pt)[
      #text(size: 14pt, weight: "bold", fill: sea, source.name)
      #h(1fr) #source.day / b#source.basis
      #linebreak()
      #source.window
      #if "before" in source [ \/ Compared with #source.before ]
    ]
  }
  if "briefing" in source {
    let note = source.briefing
    if not standalone {
      block(sticky: true, below: 6pt)[
        #text(size: 8pt, fill: muted, note.title + "   /   #" + str(note.id) + " b" + str(note.revision))
      ]
    }
    for entry in note.lines {
      if entry.heading == 1 {
        block(sticky: true, above: 14pt, below: 6pt)[
          #text(size: 11pt, weight: "bold", fill: sea, entry.text)
        ]
      } else if entry.text != "" {
        block(above: 7pt, below: 7pt, text(size: if standalone { 11pt } else { 10pt }, entry.text))
      }
    }
    v(6pt)
  }
  for s in source.sections {
    block(sticky: true, above: if brief { 5pt } else { 12pt }, below: 3pt)[
      #text(weight: "bold", s.label) #h(1fr)
      #if s.available == 0 { [Application not enabled] } else [
        #s.count selected / #s.attention need attention / #s.overdue overdue / #s.excluded excluded
      ]
      #if "before-count" in s [
        #linebreak()
        #if s.before-available == 0 { [Previously not enabled] } else [
          Previously: #s.before-count selected / #s.before-attention need attention / #s.before-overdue overdue
        ]
      ]
    ]
    if s.breakdown != "" { block(sticky: true, text(size: 9pt, fill: sea, s.breakdown)) }
    if s.count > 0 and s.available == 1 and not brief {
      let total = s.count
      block(sticky: true, height: 3pt, fill: wash, width: 100%)[
        #box(height: 3pt, fill: sea, width: (100% * s.attention / total))
      ]
    }
    let removed = s.at("removed", default: ())
    if s.rows.len() + removed.len() > 0 {
      let cells = ()
      for (i, row) in (s.rows + removed).enumerate() {
        let change = if i >= s.rows.len() { "Left selection" } else { row.at("change", default: "") }
        cells.push(text(size: 8pt, fill: muted, "#" + str(row.id) + " b" + str(row.revision)))
        cells.push(text(weight: "bold", row.title))
        cells.push([#row.status #if change != "" [#linebreak()#text(fill: sea, change)]])
        cells.push([#row.date #row.time])
      }
      table(columns: (1fr, 2.35fr, 2.8fr, 1.25fr), stroke: none,
        fill: (_, y) => if calc.odd(y) { wash },
        inset: if brief { 3pt } else { 5pt },
        table.header(..("Source", "Item", "Status / change", "Due").map(label)), ..cells)
    }
  }
}

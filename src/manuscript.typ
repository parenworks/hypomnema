#set page(paper: "a4", margin: 24mm, numbering: "1",
  header: align(right, text(size: 9pt, fill: gray, "DRAFT   /   b" + str(draft.basis))))
#set text(size: 11pt)
#set par(leading: 0.75em)
#text(size: 24pt, weight: "bold", draft.title)
#for section in draft.sections {
  heading(level: 1, section.title)
  for line in section.text.split("\n") {
    if line == "" { parbreak() }
    else { text(line); linebreak() }
  }
}
#if draft.references.len() > 0 {
  heading(level: 1, "References")
  for ref in draft.references { par(text(ref)) }
}

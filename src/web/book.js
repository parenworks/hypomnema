const workspace = document.getElementById("workspace");
function syncAppearance() {
  const theme = document.documentElement.dataset.theme;
  for (const button of workspace.querySelectorAll("[data-theme-choice]")) {
    const pressed = String(button.dataset.themeChoice === theme);
    if (button.getAttribute("aria-pressed") !== pressed) button.setAttribute("aria-pressed", pressed);
  }
}
workspace.addEventListener("click", event => {
  const choice = event.target.closest("[data-theme-choice]")?.dataset.themeChoice;
  if (!choice) return;
  applyTheme(choice);
  try {
    localStorage.setItem(themeKey, choice);
  } catch {
    // Storage may be disabled; the choice still applies to this page.
  }
});
// Fluxion can replace the controls or reconcile away client-only attributes.
new MutationObserver(syncAppearance).observe(document.documentElement, {
  childList: true, subtree: true, attributeFilter: ["data-theme", "aria-pressed"]
});
syncAppearance();

function inspectFile(button) {
  const {path, copy} = button.dataset;
  const dialog = document.createElement("dialog");
  dialog.className = "link-dialog file-dialog";
  dialog.setAttribute("aria-labelledby", "file-title");
  dialog.innerHTML = `<h3 id="file-title"></h3>
    <p class="file-path" dir="ltr"></p><p role="status"></p><pre hidden></pre>
    <footer><button type="button" class="copy-path">Copy path</button>
    <a hidden>Download copy</a><button type="button" class="primary">Close</button></footer>`;
  dialog.querySelector("h3").textContent = button.textContent;
  const location = dialog.querySelector(".file-path");
  location.textContent = path;
  const status = dialog.querySelector("[role=status]");
  const download = dialog.querySelector("a");
  const controller = new AbortController();
  dialog.querySelector(".copy-path").onclick = async event => {
    const control = event.currentTarget;
    try {
      await navigator.clipboard.writeText(path);
      control.textContent = "Copied";
    } catch {
      window.getSelection().selectAllChildren(location);
      control.textContent = "Path selected";
    }
  };
  dialog.querySelector(".primary").onclick = () => dialog.close();
  dialog.onclose = () => {
    controller.abort();
    if (download.hasAttribute("href")) URL.revokeObjectURL(download.href);
    dialog.remove();
  };
  document.body.append(dialog);
  dialog.showModal();
  if (!copy) {
    status.textContent = "This file is on the workstation. Open it in Hypomnema Desktop or attach a copy to this note.";
    return;
  }
  status.textContent = "Loading saved copy…";
  fetch(copy, {signal: controller.signal}).then(async response => {
    if (!response.ok) throw new Error();
    const binary = atob(await response.text());
    if (!dialog.open) return;
    const bytes = Uint8Array.from(binary, c => c.charCodeAt(0));
    download.href = URL.createObjectURL(new Blob([bytes], {type: "application/octet-stream"}));
    download.download = path.split("/").pop();
    download.hidden = false;
    status.textContent = copy.startsWith("/attachment/") ? "Same-name attachment from this note" : "Pinned workstation copy";
    if (bytes.length > 512 * 1024 || bytes.includes(0)) return;
    const preview = dialog.querySelector("pre");
    try {
      preview.textContent = new TextDecoder("utf-8", {fatal: true}).decode(bytes);
      preview.hidden = false;
    } catch { /* Binary attachments are download-only. */ }
  }).catch(() => { status.textContent = "This copy is unavailable. Refresh the note and try again."; });
}

let passage;
function followPassage() {
  if (!passage) return;
  const article = document.getElementById("reading-" + passage.note);
  if (!article) return;
  const target = article.querySelector(`[data-block="${passage.block}"]`);
  passage = null;
  target?.scrollIntoView({block: "center"});
}
new MutationObserver(followPassage).observe(workspace, {childList: true, subtree: true});

workspace.addEventListener("click", event => {
  const file = event.target.closest(".file-link");
  if (file) return inspectFile(file);
  const link = event.target.closest(".note-link");
  passage = link && Number(link.dataset.anchor)
    ? {note: link.dataset.paramArg, block: Number(link.dataset.anchor)} : null;
  if (passage) followPassage();
  const label = event.target.closest(".task-label");
  if (label && !event.target.closest("a,button") && !window.getSelection().toString())
    label.previousElementSibling.click();
  const mark = event.target.closest("[data-mark]")?.dataset.mark;
  if (mark) formatSelection(mark);
});

function formatSelection(mark) {
  const body = workspace.querySelector("textarea[name=body]");
  if (!body) return;
  const start = body.selectionStart, end = body.selectionEnd;
  const selected = body.value.slice(start, end);
  function insert(text, from, to) {
    body.focus();
    body.setRangeText(text, start, end);
    body.setSelectionRange(start + from, start + to);
    body.dispatchEvent(new Event("input", {bubbles: true}));
  }
  if (mark !== "link") {
    insert(mark + selected + mark, 1, selected.length + 1);
    return;
  }
  const dialog = document.createElement("dialog");
  dialog.className = "link-dialog";
  dialog.innerHTML = `<form method="dialog">
    <label>Web address<input name="address" type="url" placeholder="https://" required></label>
    <label>Label (optional)<input name="caption" type="text"></label>
    <footer><button type="button">Cancel</button><button class="primary">Insert link</button></footer>
  </form>`;
  document.body.append(dialog);
  const {address, caption} = dialog.querySelector("form").elements;
  const isUrl = /^https?:\/\//i.test(selected);
  if (isUrl) address.value = selected;
  else caption.value = selected;
  dialog.querySelector("[type=button]").onclick = () => dialog.close();
  dialog.onclose = () => { dialog.remove(); body.focus(); };
  dialog.oninput = () => { address.setCustomValidity(""); caption.setCustomValidity(""); };
  dialog.onsubmit = event => {
    event.preventDefault();
    const url = address.value.trim(), label = caption.value.trim();
    if (!/^https?:\/\/[\p{L}\p{N}.-]+(?::\d{1,5})?(?:[/?#][^\s<>"`\\[\]]*)?$/iu.test(url))
      address.setCustomValidity("Use an http:// or https:// web address.");
    if (/[[\]]/.test(label)) caption.setCustomValidity("Use a label without square brackets.");
    if (!event.target.reportValidity()) return;
    const ref = label ? `[[${url}][${label}]]` : `[[${url}]]`;
    dialog.close();
    insert(ref, ref.length, ref.length);
  };
  dialog.showModal();
  (isUrl ? caption : address).focus();
}

function updateSchedule(editor) {
  const preview = editor.querySelector(".alarm-preview");
  if (!preview) return;
  const {date, time, lead, repeat, until, deadline, title, calendar, colour, duration} = editor.elements;
  date.required = Boolean(title || time.value || lead.value || repeat.value || deadline.value);
  deadline.min = date.value || "1900-01-01";
  until.min = deadline.min;
  until.setCustomValidity(until.value && !repeat.value ? "Choose a repeat interval or clear the last date." : "");
  const start = Date.parse(`${date.value}T${time.value || "09:00"}Z`);
  const finish = new Date(start + duration.valueAsNumber * 60000);
  const end = editor.querySelector(".end-preview");
  const invalid = duration.value && (!time.value || !Number.isFinite(+finish) || finish.getUTCFullYear() > 9999);
  duration.setCustomValidity(invalid ? "Enter a start time and a valid duration, or clear the duration." : "");
  const summary = duration.value && duration.validity.valid
    ? `Ends ${finish.toISOString().slice(0, 16).replace("T", " at ")}`
    : "Leave blank for no end time.";
  if (end.textContent !== summary) end.textContent = summary;
  const existing = [...calendar.list.options].find(option =>
    option.value.toLowerCase() === calendar.value.trim().toLowerCase());
  if (existing) colour.value = existing.dataset.colour;
  colour.closest(".colour-picker").dataset.colour = colour.value;
  const hint = editor.querySelector(".calendar-hint");
  const text = existing ? "This calendar already has a colour. Enter a new name to choose another."
    : "Name a new calendar to choose its colour, or reuse an existing one.";
  if (hint.textContent !== text) hint.textContent = text;
  colour.inert = Boolean(existing);
  for (const button of editor.querySelectorAll("[data-minutes]")) {
    const pressed = String(button.dataset.minutes === lead.value);
    if (button.getAttribute("aria-pressed") !== pressed) button.setAttribute("aria-pressed", pressed);
  }
  let message = "No reminder";
  if (lead.value !== "" && lead.validity.valid && date.value && date.validity.valid) {
    // Use UTC arithmetic on the entered wall clock, not the browser's time zone.
    const alarm = new Date(start - lead.valueAsNumber * 60000);
    message = `First reminder: ${alarm.toISOString().slice(0, 16).replace("T", " at ")} local time`;
  }
  if (preview.textContent !== message) preview.textContent = message;
}
workspace.addEventListener("input", event => {
  if (event.target.closest(".schedule-form")) updateSchedule(event.target.form);
});
workspace.addEventListener("click", event => {
  const preset = event.target.closest("[data-minutes]");
  if (!preset) return;
  preset.form.elements.lead.value = preset.dataset.minutes;
  updateSchedule(preset.form);
});

// Snapshot the revision at drag start, even if a live patch replaces the card.
let moving, target;
function clearMove() {
  target?.classList.remove("drop-target");
  target = moving = null;
}
workspace.addEventListener("dragstart", event => {
  const card = event.target.closest(".planner [draggable=true]");
  if (!card) return;
  const {paramArg, revision, start, duration} = card.dataset;
  moving = {id: paramArg, rev: revision, start, duration};
  event.dataTransfer.effectAllowed = "move";
  event.dataTransfer.setData("text/plain", card.querySelector("strong").textContent);
});
function moveTarget(event) {
  const cell = event.target.closest("[data-drop-date]");
  if (!moving || !cell) return null;
  const time = cell.dataset.dropTime ?? moving.start;
  if (moving.duration && Boolean(time) !== Boolean(moving.start)) return null;
  return cell;
}
workspace.addEventListener("dragover", event => {
  const cell = moveTarget(event);
  if (target !== cell) {
    target?.classList.remove("drop-target");
    target = cell;
    target?.classList.add("drop-target");
  }
  if (cell) {
    event.preventDefault();
    event.dataTransfer.dropEffect = "move";
  }
});
workspace.addEventListener("drop", event => {
  const cell = moveTarget(event);
  if (cell) {
    event.preventDefault();
    const move = workspace.querySelector("#move-event");
    move.elements.namedItem("id").value = moving.id;
    move.elements.rev.value = moving.rev;
    move.elements.date.value = cell.dataset.dropDate;
    move.elements.time.value = cell.dataset.dropTime ?? moving.start;
    move.requestSubmit();
  }
  clearMove();
});
document.addEventListener("dragend", clearMove);

// Each hour is a fixed-height row. Split overlapping appointments into lanes.
function layoutWeek() {
  const days = new Map();
  for (const card of workspace.querySelectorAll(".slot .cal-entry[data-start]:not([data-start=''])")) {
    const {paramDate, start, duration} = card.dataset;
    const [hour, minute] = start.split(":").map(Number);
    const from = Math.min(1440 - 22, hour * 60 + minute);
    const to = Math.min(1440, from + Math.max(22, Number(duration) || 45));
    let group = days.get(paramDate);
    if (!group || group.end <= from) {
      group = {end: 0, lanes: [], cards: []};
      days.set(paramDate, group);
    }
    let lane = group.lanes.findIndex(until => until <= from);
    if (lane < 0) lane = group.lanes.length;
    group.lanes[lane] = to;
    group.end = Math.max(group.end, to);
    group.cards.push(card);
    card.style.setProperty("--offset", (from % 60) / 60);
    card.style.setProperty("--length", Math.max(22, to - from) / 60);
    card.style.setProperty("--lane", lane);
    for (const item of group.cards) item.style.setProperty("--lanes", group.lanes.length);
  }
}
new MutationObserver(layoutWeek).observe(workspace, {
  childList: true, subtree: true, attributeFilter: ["data-start", "data-duration", "data-param-date"]
});
layoutWeek();

let form;
function updateEditor() {
  const editor = workspace.querySelector(".editor");
  workspace.querySelector("aside").inert = Boolean(editor);
  const directory = workspace.querySelector(".directory");
  if (directory) directory.inert = Boolean(editor);
  if (editor && editor !== form) editor.querySelector("input")?.focus();
  form = editor;
  if (form) updateSchedule(form);
}
new MutationObserver(updateEditor).observe(workspace, {childList: true, subtree: true});
updateEditor();
document.addEventListener("keydown", event => {
  if (document.querySelector(".link-dialog[open]")) return;
  if (form && event.target.matches("textarea") && (event.metaKey || event.ctrlKey) && event.key === "k") {
    event.preventDefault();
    formatSelection("link");
  } else if (form && (event.metaKey || event.ctrlKey) && event.key === "s") {
    event.preventDefault();
    if (form.querySelector("[type=submit]")) form.requestSubmit();
  } else if (!form && event.key === "/" && !event.target.matches("input,textarea")) {
    event.preventDefault();
    workspace.querySelector("[type=search]")?.focus();
  }
});
window.addEventListener("beforeunload", event => {
  if (form) {
    event.preventDefault();
    event.returnValue = true;
  }
});

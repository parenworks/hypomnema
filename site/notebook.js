(() => {
  const draft = document.querySelector("#draft");
  const stage = document.querySelector("#planning");
  const list = document.querySelector("#items");
  const add = document.querySelector("#add");
  const save = document.querySelector("#save");
  const reset = document.querySelector(".reset");
  const status = document.querySelector("#status");
  const result = document.querySelector("#result");
  const initial = result.innerHTML;
  const step = document.querySelector("#step");
  const project = document.querySelector("#project");
  const limit = 6;

  function changed() {
    status.textContent = stage.hidden ? "" : "Update the notebook to see your changes.";
  }

  draft.addEventListener("input", changed);
  add.addEventListener("click", () => {
    const row = document.querySelector("#item").content.firstElementChild.cloneNode(true);
    const text = row.querySelector('input[type="text"]');
    row.querySelector("button").addEventListener("click", () => {
      row.remove();
      add.disabled = false;
      add.focus();
      changed();
    });
    list.append(row);
    add.disabled = list.children.length >= limit;
    text.focus();
    changed();
  });

  reset.addEventListener("click", () => {
    draft.reset();
    list.replaceChildren();
    add.disabled = false;
    stage.hidden = true;
    step.textContent = "New note";
    save.textContent = "Create note";
    result.innerHTML = initial;
    status.textContent = "";
    draft.elements.title.focus();
  });

  draft.addEventListener("submit", async event => {
    event.preventDefault();
    if (save.disabled) return;
    const fields = new URLSearchParams(new FormData(draft));
    [...list.children].forEach((row, i) => {
      fields.set(`item${i}`, row.querySelector('[type="text"]').value);
      fields.set(`day${i}`, row.querySelector('[type="date"]').value);
      if (row.querySelector('[type="checkbox"]').checked) fields.set(`done${i}`, "on");
    });
    save.disabled = reset.disabled = true;
    status.textContent = "Updating preview...";
    const first = stage.hidden;
    try {
      const response = await fetch(draft.action, {
        method: "POST", body: fields, credentials: "omit", signal: AbortSignal.timeout(10000)
      });
      if (response.status === 422) {
        status.textContent = "Enter a title, an observation and text for each checklist item.";
        return;
      }
      if (!response.ok) throw new Error("Preview unavailable");
      result.innerHTML = await response.text();
      stage.hidden = false;
      step.textContent = "Edit your note";
      save.textContent = "Update notebook";
      if (first) project.focus({preventScroll: true});
      if (status.textContent === "Updating preview...") {
        status.textContent = first ? "Note created. Now choose a project or add an item." : "Notebook updated.";
      }
      if (matchMedia("(max-width: 800px)").matches) {
        (first ? stage : result).scrollIntoView({block: "start"});
      }
    } catch {
      status.textContent = "Preview unavailable. Your draft is still here. Please try again.";
    } finally {
      save.disabled = reset.disabled = false;
    }
  });
})();

(() => {
  const days = document.querySelector(".days");
  const snapshot = document.querySelector("#snapshot");
  const error = document.querySelector("#history-error");
  let current = days.querySelector(":checked");
  let pending;

  days.addEventListener("change", async event => {
    const choice = event.target;
    pending?.abort();
    const request = new AbortController();
    pending = request;
    const timeout = setTimeout(() => request.abort(), 10000);
    error.textContent = "";
    snapshot.setAttribute("aria-busy", "true");
    try {
      const response = await fetch(`/history/${choice.value}`, {
        credentials: "omit", signal: request.signal
      });
      if (!response.ok) throw new Error("History unavailable");
      const page = await response.text();
      if (pending !== request) return;
      snapshot.innerHTML = page;
      current = choice;
    } catch {
      if (pending !== request) return;
      current.checked = true;
      error.textContent = `Could not load ${choice.value}. Still showing ${current.value}. Please try again.`;
    } finally {
      clearTimeout(timeout);
      if (pending === request) snapshot.setAttribute("aria-busy", "false");
    }
  });
})();

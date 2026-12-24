"use strict";

const $ = selector => document.querySelector(selector);
let key = location.hash.slice(1);
history.replaceState(null, "", "/");
let selected, busy = false;

function node(tag, text, className = "") {
  const element = document.createElement(tag);
  element.textContent = text;
  element.className = className;
  return element;
}

function finish(message) {
  key = "";
  $("#close").hidden = $("#refresh").hidden = $("#room").hidden = true;
  $("article").replaceChildren();
  $("nav").replaceChildren();
  $("#access").textContent = "";
  $("h1").textContent = "Shared documents";
  $("#notice").textContent = message;
}

async function post(path, headers = {}, body = "") {
  const result = await fetch(path, {
    method: "POST", credentials: "omit", cache: "no-store", redirect: "error",
    headers: {"X-Portal-Key": key, ...headers}, body
  });
  if (!result.ok) throw result.status;
  return result;
}

function select(row, reviewer) {
  selected = row.release;
  for (const button of $("nav").children)
    button.setAttribute("aria-pressed", String(button.dataset.release === String(selected)));
  const article = $("article");
  article.replaceChildren(
    node("p", `Revision b${row.revision}  /  Shared through ${row.through}`, "eyebrow"),
    node("h2", row.title), node("pre", row.source));
  if (row.review) {
    const decision = row.review.decision === "accept" ? "Accepted" : "Changes requested";
    article.append(node("h3", `${decision} on ${row.review.day}`), node("p", row.review.comment));
  } else if (reviewer) {
    const form = document.createElement("form");
    const comment = document.createElement("input");
    comment.id = "comment";
    comment.maxLength = 1000;
    comment.autocomplete = "off";
    const label = node("label", "Review note");
    label.htmlFor = comment.id;
    const changes = node("button", "Request changes");
    const accept = node("button", "Accept revision", "primary");
    changes.type = accept.type = "button";
    changes.disabled = true;
    comment.addEventListener("input", () => { changes.disabled = !comment.value.trim(); });
    form.onsubmit = event => event.preventDefault();
    function review(decision) {
      if (busy) return;
      changes.disabled = accept.disabled = true;
      update(async () => {
        await post("/review", {"X-Release": String(row.release), "X-Decision": decision}, comment.value.trim());
      }).finally(() => {
        accept.disabled = false;
        changes.disabled = !comment.value.trim();
      });
    }
    changes.onclick = () => review("changes");
    accept.onclick = () => review("accept");
    form.append(label, comment, node("small", "One response per release. Explain any changes you need."), changes, accept);
    article.append(form);
  }
}

function render(data) {
  $("h1").textContent = data.company;
  $("#access").textContent = `${data.name}  /  ${data.role}  /  Access through ${data.through}`;
  $("#refresh").hidden = $("#close").hidden = false;
  $("nav").replaceChildren();
  $("article").replaceChildren();
  $("#room").hidden = !data.releases.length;
  $("#notice").textContent = data.releases.length ? "" : "No documents are currently shared with you.";
  for (const row of data.releases) {
    const button = node("button", row.title);
    button.dataset.release = row.release;
    button.append(node("small", `b${row.revision}  /  ${row.review ? "Reviewed" : "Shared"}`));
    button.onclick = () => {
      if (!busy && selected !== row.release && mayDiscard()) select(row, data.role === "reviewer");
    };
    $("nav").append(button);
  }
  if (data.releases.length)
    select(data.releases.find(row => row.release === selected) || data.releases[0], data.role === "reviewer");
}

function mayDiscard() {
  return !$("#comment")?.value || confirm("Discard the unsent review note?");
}

async function update(action) {
  if (busy || !key) return;
  busy = true;
  try {
    if (action) await action();
    const data = await (await post("/view")).json();
    if (key) render(data);
  } catch (status) {
    if (status === 403 || !key) finish("Access unavailable. Ask the owner for a new invitation.");
    else $("#notice").textContent = "Could not confirm the update. Refresh to check before trying again.";
  } finally {
    busy = false;
  }
}

$("#refresh").onclick = () => { if (mayDiscard()) update(); };
$("#close").onclick = () => {
  if (mayDiscard()) {
    post("/close").catch(() => {});
    finish("Session ended.");
  }
};
window.addEventListener("pagehide", () => finish("Session ended."));
if (key) update(async () => {
  const session = await (await post("/enter")).json();
  key = session.pass;
  setTimeout(() => { if (key) finish("Session expired."); }, session.seconds * 1000);
});
else finish("Open the single-use invitation supplied by the owner.");

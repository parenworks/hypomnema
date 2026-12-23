const key = location.hash.slice(1);
history.replaceState(null, "", "/enter");
fetch("/unlock", {method: "POST", headers: {"X-Hypo-Key": key}})
  .then(response => {
    if (!response.ok) throw new Error();
    location.replace("/");
  })
  .catch(() => {
    document.querySelector("p").textContent = "Open the latest private link printed by hypo web.";
  });

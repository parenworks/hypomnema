// Resolve the palette before the first paint, including the private entry page.
const themeKey = "hypomnema.theme";
function applyTheme(value) {
  const theme = value === "light" ? "light" : "dark";
  document.documentElement.dataset.theme = theme;
  let scheme = document.querySelector('meta[name="color-scheme"]');
  if (!scheme) {
    scheme = document.createElement("meta");
    scheme.name = "color-scheme";
    document.head.append(scheme);
  }
  scheme.content = theme;
}
try {
  applyTheme(localStorage.getItem(themeKey));
} catch {
  applyTheme("dark");
}
window.addEventListener("storage", event => {
  if (event.key === themeKey) applyTheme(event.newValue);
});

const tabs = [...document.querySelectorAll("[data-demo]")];
const panels = [...document.querySelectorAll("[data-panel]")];

function showPreview(tab, focus = false) {
  for (const button of tabs) {
    const selected = button === tab;
    button.setAttribute("aria-selected", String(selected));
    button.tabIndex = selected ? 0 : -1;
  }
  for (const panel of panels) {
    panel.hidden = panel.dataset.panel !== tab.dataset.demo;
  }
  const watching = tab.dataset.demo === "video";
  document.querySelector(".stage").hidden = watching;
  const video = document.querySelector("video");
  if (!watching) video.pause();
  else if (!focus) video.play().catch(() => {});
  if (focus) tab.focus();
}

for (const [index, tab] of tabs.entries()) {
  tab.addEventListener("click", () => showPreview(tab));
  tab.addEventListener("keydown", (event) => {
    let next;
    if (event.key === "ArrowLeft") next = (index - 1 + tabs.length) % tabs.length;
    if (event.key === "ArrowRight") next = (index + 1) % tabs.length;
    if (event.key === "Home") next = 0;
    if (event.key === "End") next = tabs.length - 1;
    if (next === undefined) return;
    event.preventDefault();
    showPreview(tabs[next], true);
  });
}

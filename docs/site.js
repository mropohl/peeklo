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

const configuredRepository = document.querySelector('meta[name="peeklo-repository"]')?.content;
const pagesOwner = location.hostname.match(/^([a-z\d-]+)\.github\.io$/i)?.[1];
const pagesProject = location.pathname.split("/").filter(Boolean)[0];
const repository = configuredRepository || (pagesOwner && pagesProject ? `${pagesOwner}/${pagesProject}` : "");
if (/^[a-z\d-]+\/[a-z\d._-]+$/i.test(repository)) {
  const source = `https://github.com/${repository}`;
  for (const link of document.querySelectorAll("[data-github]")) {
    link.href = link.dataset.github === "releases" ? `${source}/releases` : source;
    link.hidden = false;
  }

  const download = document.querySelector('meta[name="peeklo-download"]')?.content;
  if (download?.startsWith(`${source}/releases/download/`) && download.endsWith(".zip")) {
    const link = document.querySelector('[data-github="releases"]');
    link.href = download;
    link.firstChild.textContent = "Download for Mac ";
    document.querySelector(".release-note").textContent =
      "On first launch, macOS can block Peeklo. Open System Settings → Privacy & Security and click Open Anyway.";
  }
}

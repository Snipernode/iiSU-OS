const panels = {
  library: {
    kicker: "Library",
    title: "No games indexed yet.",
    body: "The first real service will scan local folders and generate a library index."
  },
  steam: {
    kicker: "Steam",
    title: "Steam linking is planned.",
    body: "The long-term goal is to import installed Steam games and launch them from this shell."
  },
  directs: {
    kicker: "iiSU OS Direct",
    title: "Direct archive lives here.",
    body: "Future announcements, feature videos, and creator spotlights can be archived inside the system."
  },
  setup: {
    kicker: "Pop!_OS ISO",
    title: "The Pop!_OS ISO can be remastered now.",
    body: "Build the custom ISO from an official Pop!_OS source image, boot it, then use iiSU OS Setup from the desktop to apply the embedded host configuration."
  },
  accounts: {
    kicker: "Accounts",
    title: "Add an account.",
    body: "Microsoft, Google, Apple, and iiSU sign-in happen in your browser and iiSU OS never sees your password. Local accounts are real Linux users."
  },
  files: {
    kicker: "Files",
    title: "Open the file system.",
    body: "Launch COSMIC Files to browse local storage, or connect a linked cloud account so its drive appears in the file system."
  },
  settings: {
    kicker: "Settings",
    title: "System settings are starting to land.",
    body: "Wi-Fi, Bluetooth, display, storage, updates, and power controls still need real back-end wiring, but the Pop!_OS ISO path now ships the iiSU overlay and setup launchers directly in the image."
  }
};

const updateNotice = document.createElement("p");
updateNotice.className = "update-notice";
document.querySelector("#panel").appendChild(updateNotice);

const clock = document.querySelector("#clock");
const tiles = Array.from(document.querySelectorAll(".tile"));
const heroAction = document.querySelector("#hero-action");
const panelKicker = document.querySelector("#panel-kicker");
const panelTitle = document.querySelector("#panel-title");
const panelBody = document.querySelector("#panel-body");
const panelSection = document.querySelector("#panel");
const accountSection = document.querySelector("#account-panel");
const accountStatus = document.querySelector("#account-status");
const accountOptions = document.querySelector("#account-options");
const filesSection = document.querySelector("#files-panel");
const filesStatus = document.querySelector("#files-status");
const filesOptions = document.querySelector("#files-options");
const toastContainer = document.querySelector("#toast-container");

function showToast(message, kind) {
  if (!toastContainer) {
    return;
  }
  const toast = document.createElement("div");
  toast.className = "toast";
  toast.classList.add(kind || "info");
  toast.textContent = message;
  toastContainer.appendChild(toast);
  setTimeout(() => {
    toast.classList.add("toast-visible");
  }, 10);
  setTimeout(() => {
    toast.classList.add("toast-leaving");
    setTimeout(() => toast.remove(), 400);
  }, 4200);
}

const accountKinds = [
  {
    key: "microsoft",
    label: "Microsoft account",
    detail: "Sign in via your browser. iiSU OS never stores the password.",
    scheme: "iisu://accounts/add/microsoft"
  },
  {
    key: "google",
    label: "Google account",
    detail: "Sign in via your browser. iiSU OS never stores the password.",
    scheme: "iisu://accounts/add/google"
  },
  {
    key: "apple",
    label: "Apple ID",
    detail: "Sign in via your browser. iiSU OS never stores the password.",
    scheme: "iisu://accounts/add/apple"
  },
  {
    key: "local",
    label: "Local account",
    detail: "Create a real Linux user on this system (needs admin rights).",
    scheme: "iisu://accounts/add/local"
  },
  {
    key: "iisu",
    label: "iiSU account",
    detail: "Link your iiSU community profile through iisu.network.",
    scheme: "iisu://accounts/add/iisu"
  }
];

const filesActions = [
  {
    key: "open",
    label: "Open COSMIC Files",
    detail: "Browse local drives and folders in the Cosmic file manager.",
    scheme: "iisu://files/open"
  },
  {
    key: "cloud-google",
    label: "Connect Google Drive",
    detail: "Authorize your Google account so Drive mounts in the file system.",
    scheme: "iisu://files/cloud-link/google"
  },
  {
    key: "cloud-microsoft",
    label: "Connect OneDrive",
    detail: "Authorize your Microsoft account so OneDrive mounts in the file system.",
    scheme: "iisu://files/cloud-link/microsoft"
  },
  {
    key: "cloud-apple",
    label: "iCloud in the browser",
    detail: "Apple iCloud needs a browser session; open icloud.com to sync files.",
    scheme: "iisu://files/cloud-link/apple"
  },
  {
    key: "cloud-status",
    label: "Show cloud status",
    detail: "List linked cloud accounts, rclone remotes, and active mounts.",
    scheme: "iisu://files/cloud-status"
  }
];

function renderAccountOptions() {
  renderOptionList(accountOptions, accountKinds, openAccountScheme, accountStatus);
}

function renderFilesOptions() {
  renderOptionList(filesOptions, filesActions, openFilesScheme, filesStatus);
}

function openAccountScheme(scheme) {
  const kind = scheme.split("/").pop() || "";
  if (accountStatus) {
    accountStatus.textContent =
      "Opening in the system handler. Complete the sign-in in the opened window.";
  }
  showToast(`Opening ${kind} account sign-in…`, "info");
  try {
    window.location.href = scheme;
  } catch (error) {
    if (accountStatus) {
      accountStatus.textContent =
        "Could not open the handler. Use the launchers on the desktop instead.";
    }
    showToast("Could not open the account handler", "error");
  }
}

function renderOptionList(container, options, onOpen, statusNode) {
  if (!container || container.dataset.built === "true") {
    return;
  }

  for (const option of options) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "account-option";
    button.setAttribute("data-option-key", option.key);

    const title = document.createElement("strong");
    title.textContent = option.label;
    const detail = document.createElement("span");
    detail.textContent = option.detail;

    button.append(title, detail);
    button.addEventListener("click", () => onOpen(option.scheme));
    button.addEventListener("keydown", (event) => {
      if ((event.key === "Enter" || event.key === " ") && (event.repeat === false)) {
        event.preventDefault();
        onOpen(option.scheme);
      }
    });
    container.appendChild(button);
  }

  container.dataset.built = "true";
}

function openFilesScheme(scheme) {
  const pending = scheme.replace("iisu://files/", "").replace(/\//g, " ");
  if (filesStatus) {
    filesStatus.textContent = `Opening: ${pending}.`;
  }
  showToast(`Opening ${pending}…`, "info");
  try {
    window.location.href = scheme;
  } catch (error) {
    if (filesStatus) {
      filesStatus.textContent = "Could not open the Files handler.";
    }
    showToast("Could not open the Files handler", "error");
  }
}

function updateClock() {
  const now = new Date();
  clock.textContent = now.toLocaleTimeString([], {
    hour: "2-digit",
    minute: "2-digit"
  });
}

function describeUpdate(status, installed, latest, releasePage) {
  const page = releasePage || "";
  switch (status) {
    case "ahead":
      return `Local build ${installed} is ahead of the published ${latest} catalog.`;
    case "current":
      return `Up to date. Installed revision ${installed} matches the GitHub catalog.`;
    case "outdated":
      return `Update available. This system runs ${installed}; the GitHub catalog has ${latest}.`;
    case "offline":
      return "Could not reach GitHub. The system is up to date and this check is optional.";
    case "error":
      return "Update check could not be completed. The OS remains fully usable offline.";
    default:
      return `Installed revision: ${installed}`;
  }
}

function parseCatalog(catalog) {
  const system = catalog && catalog.artifacts && catalog.artifacts.system;
  if (!system || !system.version) {
    return null;
  }
  return {
    version: system.version,
    releasePage: system.releasePageUrl || ""
  };
}

async function fetchWithTimeout(url, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetch(url, { signal: controller.signal });
    clearTimeout(timer);
    return response;
  } catch (error) {
    clearTimeout(timer);
    throw error;
  }
}

async function checkForUpdates() {
  const config = window.IISU_CONFIG || {};
  const installed = config.installed || "unknown";
  const repo = config.repo || "Snipernode/iiSU-OS";
  const branch = config.branch || "popos-windows-compat";
  const catalogUrl = config.catalogUrl ||
    `https://raw.githubusercontent.com/${repo}/${branch}/updates/catalog.json`;
  const api = `https://api.github.com/repos/${repo}/commits/${branch}`;

  let latest = "unknown";
  let releasePage = "";
  let status = "error";

  let catalogFound = false;
  try {
    const response = await fetchWithTimeout(catalogUrl, 8000);
    if (response.ok) {
      const catalog = await response.json();
      const parsed = parseCatalog(catalog);
      if (parsed) {
        latest = parsed.version;
        releasePage = parsed.releasePage;
        catalogFound = true;
      }
    } else if (response.status === 403) {
      updateNotice.textContent = "Update check rate limit reached. The OS remains fully usable offline.";
      return;
    }
  } catch (error) {
    catalogFound = false;
  }

  if (!catalogFound) {
    try {
      const response = await fetchWithTimeout(api, 8000);
      if (response.ok) {
        const data = await response.json();
        latest = (data.commit && data.commit.committer && data.commit.committer.date || "").split("T")[0];
      } else if (response.status === 403) {
        updateNotice.textContent = "Update check rate limit reached. The OS remains fully usable offline.";
        return;
      }
    } catch (error) {
      status = "offline";
    }
  }

  const installedDate = installed.split("-").slice(0, 3).join("-");
  const latestDate = catalogFound ? latest.split("-").slice(0, 3).join("-") : latest;

  if (installed === "unknown") {
    status = "current";
  } else if (!latest || latest === "unknown") {
    status = "offline";
  } else if (installedDate > latestDate) {
    status = "ahead";
  } else if (installedDate === latestDate) {
    status = "current";
  } else {
    status = "outdated";
  }

  const text = describeUpdate(status, installed, latest, releasePage);
  updateNotice.textContent = text;

  if (status === "outdated") {
    showToast("An iiSU OS update is available.", "warning");
  } else if (status === "offline") {
    showToast("Update check skipped — going offline is fine.", "info");
  }

  const link = document.querySelector("#update-link");
  if (link && status === "outdated" && releasePage) {
    link.href = releasePage;
    link.textContent = "Open release page";
    link.hidden = false;
  } else if (link) {
    link.hidden = true;
  }
}

function showPanel(panelName) {
  const panel = panels[panelName] ?? panels.library;

  panelKicker.textContent = panel.kicker;
  panelTitle.textContent = panel.title;
  panelBody.textContent = panel.body;

  const activePanel =
    panelName === "accounts" ? accountSection :
    panelName === "files" ? filesSection : null;

  if (panelName === "accounts") {
    renderAccountOptions();
  } else if (panelName === "files") {
    renderFilesOptions();
  }

  for (const section of [panelSection, accountSection, filesSection]) {
    if (section) {
      section.hidden = section !== activePanel && !(section === panelSection && !activePanel);
    }
  }

  for (const tile of tiles) {
    tile.classList.toggle("is-active", tile.dataset.panel === panelName);
  }
}

function moveFocus(direction) {
  const currentIndex = tiles.indexOf(document.activeElement);
  const fallbackIndex = tiles.findIndex((tile) => tile.classList.contains("is-active"));
  const index = currentIndex >= 0 ? currentIndex : fallbackIndex;
  const nextIndex = (index + direction + tiles.length) % tiles.length;

  tiles[nextIndex].focus();
  tiles[nextIndex].click();
}

for (const tile of tiles) {
  tile.addEventListener("click", () => showPanel(tile.dataset.panel));
}

if (heroAction) {
  heroAction.addEventListener("click", () => showPanel("setup"));
}

window.addEventListener("keydown", (event) => {
  if (event.key === "ArrowRight" || event.key === "ArrowDown") {
    event.preventDefault();
    moveFocus(1);
  }

  if (event.key === "ArrowLeft" || event.key === "ArrowUp") {
    event.preventDefault();
    moveFocus(-1);
  }
});

updateClock();
setInterval(updateClock, 1000);
checkForUpdates();

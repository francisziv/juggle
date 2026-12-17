// Runs inside claude.ai and chatgpt.com tabs. Watches the page and reports this tab's status:
// "thinking" while Claude is answering, "waiting" when Claude asks for approval, "done" when it finished.
// It reports only after Claude has worked in this tab at least once, so idle claude.ai tabs stay out of the panel.

// The page's buttons and labels, as claude.ai shows them today. If claude.ai changes, these are the lines to update.
const IS_CHATGPT = location.hostname === "chatgpt.com";
const STOP_BUTTON = IS_CHATGPT
  ? 'button[data-testid="stop-button"], button[aria-label^="Stop" i]'
  : 'button[aria-label*="Stop" i]';
const APPROVAL_TEXT = /^(allow once|always allow|allow for this chat|allow|approve|deny)$/i;

let seenWork = false;
let lastSent = "";
let timer = null;

// Claude asking you a multiple-choice question shows this label above the options.
const QUESTION_LABEL = "Asking a question";

function isAskingQuestion() {
  const xpath = `//*[normalize-space(text())="${QUESTION_LABEL}"]`;
  return !!document.evaluate(xpath, document.body, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null).singleNodeValue;
}

function detectStatus() {
  // Something waiting for you wins over "thinking".
  if (isAskingQuestion()) return "waiting";
  const buttons = document.querySelectorAll("button");
  for (const b of buttons) {
    if (APPROVAL_TEXT.test((b.textContent || "").trim())) return "waiting";
  }
  if (document.querySelector(STOP_BUTTON)) return "thinking";
  return "done";
}

function chatTitle() {
  if (IS_CHATGPT) return document.title.replace(/^ChatGPT\s*[-–|]\s*|\s*[-–|]\s*ChatGPT$/i, "").trim() || "ChatGPT chat";
  return document.title.replace(/\s*[-–|]\s*Claude\s*$/i, "").trim() || "Claude chat";
}

function report() {
  timer = null;
  const status = detectStatus();
  if (status !== "done") seenWork = true;
  if (!seenWork) return;

  const url = location.origin + location.pathname; // no query or hash
  const title = chatTitle();
  const key = `${status}|${title}|${url}`;
  if (key === lastSent) return;
  lastSent = key;

  try {
    chrome.runtime.sendMessage({ type: "status", status, title, url });
  } catch (e) {
    // The extension was reloaded; this old copy of the script just stops.
  }
}

// React to page changes (debounced), instead of checking on a timer.
new MutationObserver(() => {
  if (!timer) timer = setTimeout(report, 400);
}).observe(document.documentElement, { subtree: true, childList: true, attributes: true, attributeFilter: ["aria-label", "disabled"] });

report();

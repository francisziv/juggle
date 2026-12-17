// Runs inside claude.ai tabs. It tells the Juggle app on this Mac two things:
// 1. The status of the chat open in this tab, from the moment it is open: "thinking" while Claude is
//    answering, "waiting" when Claude asks for approval or asks a question, "done" otherwise.
// 2. The account's chats of the last 24 hours (title and time only), so they are listed without opening each.
// Titles are the ones Claude gave the chats. Everything goes to the app on 127.0.0.1 and nowhere else.

// The page's buttons and labels, as claude.ai shows them today. If claude.ai changes, these are the lines to update.
const STOP_BUTTON = 'button[aria-label*="Stop" i]';
const APPROVAL_TEXT = /^(allow once|always allow|allow for this chat|allow|approve|deny)$/i;
// Claude asking you a multiple-choice question shows this label above the options.
const QUESTION_LABEL = "Asking a question";
const CHAT_PATH = /^\/chat\/([0-9a-z-]{8,})/i;

const RECENT_MS = 24 * 3600 * 1000;
const LIST_EVERY_MS = 5 * 60 * 1000;
const REPEAT_MS = 20 * 1000;

let lastSent = "";
let lastStatus = "done";
let timer = null;
let account = "";
let alive = true;

function send(message) {
  if (!alive) return;
  try {
    chrome.runtime.sendMessage(message);
  } catch (e) {
    // The extension was reloaded: this old copy of the script stops, the new copy takes over.
    alive = false;
    observer.disconnect();
    clearInterval(repeatTimer);
    clearInterval(listTimer);
  }
}

// ---- 1. The chat open in this tab ----

function chatId() {
  const m = location.pathname.match(CHAT_PATH);
  return m ? m[1] : null;
}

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

// The chat's name as Claude set it (the tab's title). Empty until the chat has one.
function chatTitle() {
  const title = document.title.replace(/\s*[-–|]\s*Claude\s*$/i, "").trim();
  return /^claude$/i.test(title) ? "" : title;
}

function report(force) {
  timer = null;
  const id = chatId();
  if (!id) return; // not a chat: the home page, settings, a project page…

  const status = detectStatus();
  const url = `${location.origin}/chat/${id}`;
  const title = chatTitle();
  // The user is looking at this chat when its tab is the one in front and Chrome has the keyboard.
  const visible = document.visibilityState === "visible" && document.hasFocus();
  const key = `${id}|${status}|${title}|${account}|${visible}`;
  const finished = lastStatus !== "done" && status === "done";
  lastStatus = status;
  if (key === lastSent && !force) return;
  lastSent = key;
  send({ type: "status", id, status, title, url, account, visible });
  // A chat that just finished may be new or renamed: refresh the list soon.
  if (finished) setTimeout(reportRecent, 4000);
}

// React to page changes (debounced), instead of checking on a timer.
const observer = new MutationObserver(() => {
  if (!timer) timer = setTimeout(report, 400);
});
observer.observe(document.documentElement, {
  subtree: true, childList: true, attributes: true, attributeFilter: ["aria-label", "disabled"],
});

// Coming back to the tab is "seeing" the chat (or the Claude Code session it shows).
document.addEventListener("visibilitychange", () => { report(); if (!document.hidden) send({ type: "poll", account }); });
window.addEventListener("focus", () => { report(); send({ type: "poll", account }); });

// While Claude is working or waiting, repeat the status: if this tab is closed, the app notices the silence.
const repeatTimer = setInterval(() => {
  if (lastStatus !== "done") report(true);
}, REPEAT_MS);

// ---- 2. The account and its recent chats ----
// Read from claude.ai itself, the same way the page fills its own sidebar. These addresses aren't a
// documented API: if one stops working, this part is skipped and only open tabs are listed.

async function getJSON(path) {
  const response = await fetch(path, { credentials: "include", headers: { accept: "application/json" } });
  if (!response.ok) throw new Error(`${path}: ${response.status}`);
  return response.json();
}

function cookie(name) {
  const m = document.cookie.match(new RegExp(`(?:^|; )${name}=([^;]+)`));
  return m ? decodeURIComponent(m[1]) : "";
}

let orgId = "";

async function findAccount() {
  let orgs = [];
  try {
    const answer = await getJSON("/api/organizations");
    orgs = Array.isArray(answer) ? answer : [];
  } catch (e) { /* signed out, or the address changed */ }
  const active = cookie("lastActiveOrg");
  const org = orgs.find((o) => o.uuid === active) || orgs.find((o) => (o.capabilities || []).includes("chat")) || orgs[0];
  orgId = (org && org.uuid) || active;

  // The account's email is the name shown in Juggle.
  for (const path of ["/api/account", "/api/bootstrap"]) {
    if (account) break;
    try {
      const answer = await getJSON(path);
      account = answer.email_address || (answer.account && answer.account.email_address) || "";
    } catch (e) { /* try the next one */ }
  }
  if (!account && org && org.name) account = org.name.replace(/[’']s Organi[sz]ation$/i, "");
  // When the same email is in several organizations, say which one this is.
  if (account && org && org.name && orgs.length > 1 && !org.name.toLowerCase().startsWith(account.toLowerCase())) {
    account = `${account} (${org.name})`;
  }
}

async function reportRecent() {
  if (!alive) return;
  if (!orgId) await findAccount();
  if (!orgId) return;
  let chats;
  try {
    const answer = await getJSON(`/api/organizations/${orgId}/chat_conversations?limit=60`);
    chats = Array.isArray(answer) ? answer : answer.data || answer.conversations || [];
  } catch (e) {
    return;
  }
  const since = Date.now() - RECENT_MS;
  const sessions = chats
    .filter((c) => c && c.uuid && c.updated_at && Date.parse(c.updated_at) > since)
    .slice(0, 100)
    .map((c) => ({ id: c.uuid, title: c.name || "", updated_at: c.updated_at }));
  send({ type: "list", account, sessions });
}

const listTimer = setInterval(reportRecent, LIST_EVERY_MS);

(async () => {
  report();
  await findAccount();
  report(); // again, now with the account
  await reportRecent();
})();

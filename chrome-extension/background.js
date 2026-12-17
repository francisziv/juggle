// Forwards what each claude.ai tab reports to the Juggle app on this Mac (local only).
const APP_URL = "http://127.0.0.1:47823/event";

async function post(body) {
  try {
    await fetch(APP_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Juggle": "1" },
      body: JSON.stringify(body),
    });
  } catch (e) {
    // The app isn't running; nothing to do.
  }
}

// Which chat each tab shows, kept in session storage: Chrome stops this script when it is idle, and
// a tab closed after that must still be known.
async function tabChats() {
  return (await chrome.storage.session.get("tabChats")).tabChats || {};
}

async function rememberTab(tabId, chat) {
  const map = await tabChats();
  if (map[tabId] === chat) return;
  map[tabId] = chat;
  await chrome.storage.session.set({ tabChats: map });
}

// A closed tab: its chat leaves Juggle's list, unless another tab still shows it.
chrome.tabs.onRemoved.addListener(async (tabId) => {
  const map = await tabChats();
  const chat = map[tabId];
  if (!chat) return;
  delete map[tabId];
  await chrome.storage.session.set({ tabChats: map });
  if (Object.values(map).includes(chat)) return;
  post({ session_id: `web-${chat}`, hook_event_name: "ExternalClosed", source: "Chrome" });
});

chrome.runtime.onMessage.addListener((msg, sender) => {
  if (!sender.tab) return;
  if (msg?.type === "status" && msg.id) {
    rememberTab(sender.tab.id, msg.id);
    // One row per chat (not per tab): it stays listed when the tab moves on to another chat, and leaves
    // when the last tab showing it is closed.
    post({
      session_id: `web-${msg.id}`,
      hook_event_name: "ExternalStatus",
      source: "Chrome",
      status: msg.status,
      title: msg.title,
      url: msg.url,
      account: msg.account,
      visible: msg.visible,
    });
  } else if (msg?.type === "list") {
    // The account's chats of the last 24 hours.
    post({
      hook_event_name: "ExternalList",
      source: "Chrome",
      account: msg.account,
      sessions: msg.sessions,
    });
  }
});

// Tabs that were already open when the extension was installed or reloaded don't have its script yet:
// add it, so their chats show up without reloading each tab.
chrome.runtime.onInstalled.addListener(async () => {
  const tabs = await chrome.tabs.query({ url: "https://claude.ai/*" });
  for (const tab of tabs) {
    chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ["content.js"] }).catch(() => {});
  }
});

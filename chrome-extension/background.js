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

chrome.runtime.onMessage.addListener((msg, sender) => {
  if (!sender.tab) return;
  if (msg?.type === "status" && msg.id) {
    // One row per chat (not per tab), so it stays listed when the tab moves on or closes.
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

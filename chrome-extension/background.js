// Forwards each claude.ai or chatgpt.com tab's status to the Juggle app on this Mac (local only).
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

const sessionId = (tabId) => `chrome-${tabId}`;

chrome.runtime.onMessage.addListener((msg, sender) => {
  if (msg?.type !== "status" || !sender.tab) return;
  post({
    session_id: sessionId(sender.tab.id),
    hook_event_name: "ExternalStatus",
    source: "Chrome",
    status: msg.status,
    title: msg.title,
    url: msg.url,
  });
});

// Tab closed → remove it from the panel.
chrome.tabs.onRemoved.addListener((tabId) => {
  post({ session_id: sessionId(tabId), hook_event_name: "SessionEnd" });
});

// Tab left claude.ai / chatgpt.com → remove it too.
chrome.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url && !/^https:\/\/(claude\.ai|chatgpt\.com)\//.test(changeInfo.url)) {
    post({ session_id: sessionId(tabId), hook_event_name: "SessionEnd" });
  }
});

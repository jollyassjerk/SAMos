// Performs a genuinely trusted (isTrusted=true) Enter key press using the DevTools protocol,
// because YouTube ignores synthetic click events on the Skip button.
// Uses key events (not coordinate mouse events) so no window gets raised/activated.
const attached = new Set();

async function ensureAttached(tabId) {
  if (attached.has(tabId)) return;
  try {
    await chrome.debugger.attach({ tabId }, '1.3');
    attached.add(tabId);
  } catch (e) {
    if (/already attached/i.test(e.message)) attached.add(tabId);
    else throw e;
  }
}

async function detach(tabId) {
  if (!attached.has(tabId)) return;
  attached.delete(tabId);
  try { await chrome.debugger.detach({ tabId }); } catch (e) { /* already gone */ }
}

const cmd = (tabId, method, params) => chrome.debugger.sendCommand({ tabId }, method, params);

// Clicks via focusing the button (content script does that) + a trusted Enter key.
// Key events do NOT activate/raise the window the way a coordinate mouse press can.
async function trustedEnter(tabId) {
  const key = { key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 };
  await cmd(tabId, 'Input.dispatchKeyEvent', { type: 'rawKeyDown', ...key });
  await cmd(tabId, 'Input.dispatchKeyEvent', { type: 'keyUp', ...key });
}

chrome.debugger.onDetach.addListener((src) => attached.delete(src.tabId));
chrome.tabs.onRemoved.addListener((tabId) => attached.delete(tabId));

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  const tabId = sender.tab && sender.tab.id;
  if (tabId == null) return;

  (async () => {
    try {
      if (msg.type === 'attach') {
        await ensureAttached(tabId);
      } else if (msg.type === 'detach') {
        await detach(tabId);
      } else if (msg.type === 'trustedEnter') {
        await ensureAttached(tabId);
        try {
          await trustedEnter(tabId);
        } catch (e) {
          // Debugger may have been detached behind our back (e.g. user dismissed the banner). Retry once.
          attached.delete(tabId);
          await ensureAttached(tabId);
          await trustedEnter(tabId);
        }
      }
      sendResponse({ ok: true });
    } catch (e) {
      sendResponse({ ok: false, error: e.message });
    }
  })();

  return true; // keep channel open for async response
});

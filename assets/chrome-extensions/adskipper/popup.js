const enabled = document.getElementById('enabled');
const vol = document.getElementById('vol');
chrome.storage.sync.get({ enabled: true, fillerVolume: 0.5 }, (s) => {
  enabled.checked = s.enabled;
  vol.value = s.fillerVolume;
});
enabled.addEventListener('change', () => chrome.storage.sync.set({ enabled: enabled.checked }));
vol.addEventListener('input', () => chrome.storage.sync.set({ fillerVolume: parseFloat(vol.value) }));

(() => {
  'use strict';

  const POLL_MS = 200;

  // Selectors that indicate an ad is playing (YouTube Music reuses the YouTube player).
  const AD_SELECTORS = [
    '#movie_player.ad-showing',
    '.html5-video-player.ad-showing',
    '.ytp-ad-player-overlay',
    '.ytp-ad-player-overlay-layout',
    '.video-ads .ytp-ad-module:not(:empty)'
  ];

  // Selectors for the skip button - ordered by specificity.
  const SKIP_SELECTORS = [
    '.ytp-ad-skip-button-modern',
    '.ytp-ad-skip-button-icon-delhi',
    '.ytp-ad-skip-button-container button',
    '.ytp-ad-skip-button-container-detached button',
    '.ytp-ad-skip-button-slot button',
    '.ytp-ad-skip-button',
    '.ytp-skip-ad-button',
    'button.ytp-ad-skip-button-modern',
    'button.ytp-ad-skip-button-icon-delhi'
  ];

  const settings = { enabled: true, fillerVolume: 0.5, debug: true };
  const log = (...a) => {
    const msg = '[YTM-AdSkipper] ' + a.map(x => typeof x === 'object' ? JSON.stringify(x) : x).join(' ');
    console.log('%c' + msg, 'color:#f0a');
    // Persist to sessionStorage for post-freeze inspection
    try {
      const logs = JSON.parse(sessionStorage.getItem('ytm-adskipper-logs') || '[]');
      logs.push({ time: Date.now(), msg });
      if (logs.length > 200) logs.shift();
      sessionStorage.setItem('ytm-adskipper-logs', JSON.stringify(logs));
    } catch {}
  };
  let adActive = false;
  let prevMuted = false;
  let lastClickAttempt = 0;
  const CLICK_COOLDOWN_MS = 500; // retry faster if click fails

  // ---------- Filler music (generated with WebAudio, no assets needed) ----------
  const Filler = {
    ctx: null,
    master: null,
    timer: null,
    running: false,
    chords: [
      [196.00, 246.94, 293.66, 392.00], // G
      [164.81, 246.94, 329.63, 392.00], // Em
      [130.81, 196.00, 261.63, 329.63], // C
      [146.83, 220.00, 293.66, 369.99]  // D
    ],
    step: 0,

    ensureCtx() {
      if (!this.ctx) {
        this.ctx = new (window.AudioContext || window.webkitAudioContext)();
        this.master = this.ctx.createGain();
        this.master.gain.value = 0;
        this.master.connect(this.ctx.destination);
      }
      if (this.ctx.state === 'suspended') this.ctx.resume().catch(() => {});
    },

    playChord() {
      const ctx = this.ctx, now = ctx.currentTime, dur = 4.5;
      const notes = this.chords[this.step++ % this.chords.length];
      notes.forEach((freq, i) => {
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = i % 2 ? 'triangle' : 'sine';
        osc.frequency.value = freq;
        osc.detune.value = (Math.random() - 0.5) * 8;
        g.gain.setValueAtTime(0, now);
        g.gain.linearRampToValueAtTime(0.18, now + 1.2);
        g.gain.linearRampToValueAtTime(0, now + dur);
        osc.connect(g).connect(this.master);
        osc.start(now);
        osc.stop(now + dur + 0.1);
      });
    },

    start() {
      if (this.running) return;
      this.running = true;
      this.ensureCtx();
      log('Filler start; AudioContext state =', this.ctx.state, '(must be "running" to be audible)');
      const t = this.ctx.currentTime;
      this.master.gain.cancelScheduledValues(t);
      this.master.gain.setTargetAtTime(settings.fillerVolume * 0.6, t, 0.3);
      this.playChord();
      this.timer = setInterval(() => this.playChord(), 4000);
    },

    stop() {
      if (!this.running) return;
      this.running = false;
      log('Filler stop');
      clearInterval(this.timer);
      this.timer = null;
      if (this.ctx) {
        const t = this.ctx.currentTime;
        this.master.gain.cancelScheduledValues(t);
        this.master.gain.setTargetAtTime(0, t, 0.05);
      }
    },

    refreshVolume() {
      if (this.running && this.ctx) {
        this.master.gain.setTargetAtTime(settings.fillerVolume * 0.6, this.ctx.currentTime, 0.1);
      }
    }
  };

  // ---------- Helpers ----------
  const isVisible = (el) => {
    if (!el) return false;
    const r = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none';
  };

  const matchedAdSelector = () => AD_SELECTORS.find((sel) => document.querySelector(sel)) || null;
  const isAdPlaying = () => !!matchedAdSelector();

  const findSkipButton = () => {
    // 1. Try specific selectors first (most reliable)
    for (const sel of SKIP_SELECTORS) {
      for (const el of document.querySelectorAll(sel)) {
        if (isVisible(el)) return el;
      }
    }

    // 2. Text-based fallback: find "Skip" text and click its button ancestor
    const skipTextElements = document.querySelectorAll('div.ytp-ad-skip-button-text, div[id^="ad-text"]');
    for (const textEl of skipTextElements) {
      if (/^\s*skip\s*$/i.test(textEl.textContent || '') && isVisible(textEl)) {
        const btn = textEl.closest('button');
        if (btn && isVisible(btn)) return btn;
        // Also try parent container's button
        const containerBtn = textEl.closest('.ytp-ad-skip-button-container, .ytp-ad-skip-button-container-detached')?.querySelector('button');
        if (containerBtn && isVisible(containerBtn)) return containerBtn;
      }
    }

    // 3. Broad search: any button containing "Skip" text in ad-related containers
    const scope = document.querySelector('.video-ads, .ytp-ad-player-overlay, #movie_player, .html5-video-player');
    if (scope) {
      for (const b of scope.querySelectorAll('button')) {
        if (/^\s*skip\s*$/i.test(b.textContent || '') && isVisible(b)) return b;
        const childText = b.querySelector('.ytp-ad-skip-button-text, [id^="ad-text"]');
        if (childText && /^\s*skip\s*$/i.test(childText.textContent || '') && isVisible(b)) return b;
      }
    }

    // 4. Last resort: find the container and get its button
    const container = document.querySelector('.ytp-ad-skip-button-container, .ytp-ad-skip-button-container-detached');
    if (container) {
      const btn = container.querySelector('button');
      if (btn && isVisible(btn)) return btn;
    }

    return null;
  };

  const getVideo = () => document.querySelector('video');

  // Trusted "click": focus the button in-page, then ask the background worker to send a trusted Enter key
// via the DevTools protocol. Key events activate buttons without OS-level mouse press,
// so the music window/tab is never raised or focused.
  function clickSkipButton(btn) {
    if (!btn) return false;

    const now = Date.now();
    if (now - lastClickAttempt < CLICK_COOLDOWN_MS) return false;

    const rect = btn.getBoundingClientRect();
    if (rect.width === 0 || rect.height === 0) return false;

    const style = getComputedStyle(btn);
    if (parseFloat(style.opacity || '1') < 0.5 || style.pointerEvents === 'none') return false;

    // Must say "Skip" (not "You can skip in X")
    const textEl = btn.querySelector('.ytp-ad-skip-button-text, [id^="ad-text"]');
    const btnText = (textEl?.textContent || btn.textContent || '').trim().toLowerCase();
    if (!/^skip(\s*ads?)?$/.test(btnText)) return false;

    lastClickAttempt = now;
    // Renderer-internal focus only — does NOT raise/activate the OS window.
    btn.focus({ preventScroll: true });
    log('Trusted Enter on skip button | focused:', document.activeElement === btn || btn.contains(document.activeElement));

    try {
      chrome.runtime.sendMessage({ type: 'trustedEnter' }, (resp) => {
        if (chrome.runtime.lastError) log('sendMessage error:', chrome.runtime.lastError.message);
        else log('background replied:', resp);
      });
    } catch (e) {
      log('sendMessage threw (reload the tab after reloading the extension):', e.message);
    }
    return true;
  }

  // Diagnostic: tells us whether a click actually reached the skip button and whether it was trusted.
  document.addEventListener('click', (e) => {
    const t = e.target;
    if (t && t.closest && t.closest('[class*="ytp-ad-skip"]')) {
      log('CLICK reached skip button | isTrusted =', e.isTrusted);
    }
  }, true);

  // ---------- Main loop ----------
  function endAd() {
    log('AD ENDED, restoring mute =', prevMuted);
    adActive = false;
    Filler.stop();
    const v = getVideo();
    if (v) v.muted = prevMuted;
    chrome.runtime.sendMessage({ type: 'detach' }, () => void chrome.runtime.lastError);
  }

  function tick() {
    if (!settings.enabled) {
      if (adActive) endAd();
      return;
    }

    const ad = isAdPlaying();
    const video = getVideo();

    if (ad && !adActive) {
      adActive = true;
      prevMuted = video ? video.muted : false;
      log('AD DETECTED via', matchedAdSelector(), '| video found:', !!video, '| prevMuted:', prevMuted);
      Filler.start();
      chrome.runtime.sendMessage({ type: 'attach' }, () => void chrome.runtime.lastError);
    }

    if (ad) {
      if (video && !video.muted) video.muted = true;
      const btn = findSkipButton();
      if (btn) clickSkipButton(btn);
    } else if (adActive) {
      endAd();
    }
  }

  // Lightweight polling only — no heavy MutationObserver on document
  const tickTimer = setInterval(tick, POLL_MS);

  // Targeted observer only on ad containers (added/removed), not whole document
  const adObserver = new MutationObserver(() => tick());
  const observeAdContainers = () => {
    const containers = document.querySelectorAll('.video-ads, .ytp-ad-player-overlay, #movie_player, .html5-video-player');
    containers.forEach(c => adObserver.observe(c, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] }));
  };
  observeAdContainers();
  // Re-scan for new ad containers periodically
  setInterval(observeAdContainers, 5000);

  // Browsers require a user gesture before audio can start; unlock on first interaction.
  const unlock = () => { Filler.ensureCtx(); };
  window.addEventListener('pointerdown', unlock, { once: true, capture: true });
  window.addEventListener('keydown', unlock, { once: true, capture: true });


  // ---------- Diagnostics ----------
  function dump() {
    const v = getVideo();
    const player = document.querySelector('#movie_player');
    const adish = [...document.querySelectorAll('[class*="ad-"],[class*="-ad"],[class*="advert"],[id*="advert"],[class*="ytp-ad"]')]
      .filter((e) => !e.matches('script,style'))
      .slice(0, 25)
      .map((e) => `${e.tagName.toLowerCase()}#${e.id}.${(e.className && e.className.baseVal === undefined ? e.className : '').toString().trim().replace(/\s+/g, '.')} visible=${isVisible(e)}`);
    console.group('%c[YTM-AdSkipper] DUMP', 'color:#f0a');
    console.log('enabled:', settings.enabled, '| adActive:', adActive, '| matched selector:', matchedAdSelector());
    console.log('#movie_player found:', !!player, '| classes:', player && player.className);
    console.log('video:', v && { muted: v.muted, paused: v.paused, volume: v.volume, currentTime: v.currentTime, duration: v.duration });
    console.log('player bar text:', (document.querySelector('ytmusic-player-bar')?.innerText || '').replace(/\s+/g, ' ').slice(0, 200));
    console.log('skip button found:', findSkipButton());
    console.log('AudioContext state:', Filler.ctx && Filler.ctx.state);
    console.log('ad-like elements:', adish);
    console.groupEnd();
  }
  window.addEventListener('keydown', (e) => {
    if (e.altKey && e.shiftKey && e.code === 'KeyD') dump();
  }, true);

  // Heartbeat every 5s so you can confirm the script is alive and what it sees
  setInterval(() => {
    const v = getVideo();
    log('heartbeat | ad:', isAdPlaying(), '| video:', !!v, '| muted:', v && v.muted);
  }, 5000);

  // Expose log retrieval for debugging
  window.ytmAdSkipperGetLogs = () => {
    try { return JSON.parse(sessionStorage.getItem('ytm-adskipper-logs') || '[]'); } catch { return []; }
  };
  window.ytmAdSkipperClearLogs = () => sessionStorage.removeItem('ytm-adskipper-logs');

  log('Content script loaded on', location.href, '- press Alt+Shift+D during an ad for a full dump');
  log('Run ytmAdSkipperGetLogs() in console to see persisted logs after a freeze');

  // ---------- Settings ----------
  chrome.storage.sync.get(settings, (s) => Object.assign(settings, s));
  chrome.storage.onChanged.addListener((changes) => {
    for (const [k, { newValue }] of Object.entries(changes)) settings[k] = newValue;
    Filler.refreshVolume();
  });
})();
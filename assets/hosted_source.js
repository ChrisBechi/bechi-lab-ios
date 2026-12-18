// Provider-session adapter. Video rendering and controls live in native Flutter.
// Never click, solve, change or fabricate a human-verification grant.
(() => {
  'use strict';
  const players = new Set(['xn--tckasiu6cvova0eb5fua2449g98vg.best', 'xn--80adalaab0boiodbce7addhh.delivery']);
  const doc = crypto.getRandomValues(new Uint32Array(4)).join('-');
  const providerAddresses = new Map();
  const providerResources = new Map();
  let loaderReported = false;
  let videoSelection, protectedPage = false;
  let target = window.__bechiHostedTarget, busy = false, prepared = '', sent = '', human = false, failed = false, announced = false;
  const normalize = value => String(value).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  function post(type, extra = {}) {
    window.webkit?.messageHandlers?.bechiHosted?.postMessage({type, document: doc, documentURL: location.href, epoch: target?.epoch, ...extra});
  }
  function rootPage() {
    return target?.kind === 'superflix' && location.origin === 'https://superflixapi.boats' && [target.root, target.url].includes(location.origin + location.pathname);
  }
  function playerPage() {
    return bysePage() || target?.kind === 'c7' && location.origin + location.pathname === target.url || target?.kind === 'superflix' && players.has(location.hostname) && /^\/video\/[a-f0-9]{32}$/.test(location.pathname);
  }
  function bysePage() {
    const id = target?.kind === 'byse' && /^https:\/\/bysebuho[.]com\/e\/([A-Za-z0-9]{10,32})$/.exec(target.url)?.[1];
    return !!id && (location.hostname === 'bysebuho.com' && location.pathname === '/e/'+id ||
      ['n1mwq.org','fpgvjbo5k8c8rd.org','bxpway.org'].includes(location.hostname) && new RegExp('^/[A-Za-z0-9]{1,24}/'+id+'$').test(location.pathname));
  }
  function allowedMedia(value) {
    try { if (typeof value !== 'string' || !value.trim()) return false; const u = new URL(value, location.origin + location.pathname); return u.protocol === 'https:' && !u.username && !u.password && !u.port; } catch { return false; }
  }
  window.addEventListener?.('message', event => {
    // Observe the widget's real request for interaction. Never click it or
    // handle its response token; validation remains in the official document.
    if (event.origin !== 'https://challenges.cloudflare.com' ||
        event.data?.source !== 'cloudflare-challenge' || event.data?.event !== 'interactiveBegin' ||
        !event.source || event.source === window ||
        !rootPage() && !playerPage() || human) return;
    human = true; post('human');
  });
  function protect() {
    if (protectedPage || !rootPage() && !playerPage()) return;
    protectedPage = true;
    window.open = () => null;
    document.addEventListener('click', event => {
      const a = event.target?.closest?.('a[target="_blank"]');
      if (a) { event.preventDefault(); event.stopImmediatePropagation(); }
    }, true);
  }
  // C7 can mount Video.js instead of JW. Only use the active tech in the
  // selected episode's frame. The title can say 1080p while it starts at 360p.
  function c7VideoSource() {
    const video = document.querySelector('.video-js[id] video.vjs-tech');
    const root = video?.closest('.video-js');
    const player = root && window.videojs?.getPlayer?.(root.id);
    const source = player?.currentSource?.();
    if (source?.type !== 'video/mp4' || !allowedMedia(source.src)) return;
    const url = new URL(source.src, location.origin + location.pathname);
    if (url.href !== (video.currentSrc || video.src)) return;
    protect();
    video.muted = true;
    if (!video.paused) video.pause();
    if (videoSelection?.root !== root) videoSelection = {root, polls: 0};
    const state = videoSelection;
    const settings = root.querySelector('button.vjs-settings-button');
    if (!human && settings && !settings.disabled && !state.opened && settings.getAttribute('aria-expanded') !== 'true') {
      state.opened = true;
      settings.click();
    }
    const levels = [...root.querySelectorAll('.vjs-settings-chips button.vjs-settings-chip')]
      .filter(b => !b.disabled && /^\d{3,4}p$/i.test(b.textContent.trim()))
      .sort((a, b) => parseInt(b.textContent, 10) - parseInt(a.textContent, 10));
    const selected = levels.find(b => b.classList.contains('is-selected'));
    // The menu mounts asynchronously. Request one resolution once and let
    // the tech switch sources before handing the file to the native player.
    if (!human && !state.previous && state.polls++ < 4) {
      if (!levels.length) return;
      if (levels[0] !== selected) {
        state.previous = url.href;
        state.polls = 0;
        levels[0].click();
        return;
      }
    }
    const switching = state.previous === url.href;
    if (switching && state.polls++ < 8) return;
    if (state.opened && settings?.getAttribute('aria-expanded') === 'true') settings.click();
    const height = video.videoHeight || (!switching && selected ? parseInt(selected.textContent, 10) : 0);
    return {file: source.src, type: 'mp4', label: height ? height + 'p' : 'Automática'};
  }
  async function principal(page) {
    const movie = page.movie, id = movie ? window.CURRENT_EPISODE?.ID || (typeof INITIAL_CONTENT_ID === 'number' ? INITIAL_CONTENT_ID : undefined) : window.ALL_EPISODES?.[page.season]?.find(e => Number(e.epi_num) === page.episode)?.ID;
    if (!Number.isSafeInteger(id) || id <= 0 || typeof window.fetchBootstrapOptions !== 'function' || typeof window.requirePageTokenClient !== 'function' || typeof window.sfEdgeHeaders !== 'function' || window.API_URL_SOURCE !== '/player/source') return false;
    const rows = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(Error('SOURCE_OPTIONS_TIMEOUT')), 20000);
      window.fetchBootstrapOptions(id, rows => { clearTimeout(timer); resolve(rows); }, () => { clearTimeout(timer); reject(Error('SOURCE_OPTIONS')); });
    });
    if (target.epoch !== page.epoch) return false;
    const row = rows.find(v => String(v.type) === '1' && !v.can_download && !v.is_fake && !v.is_fallback_mode);
    if (!row || !String(row.ID)) throw Error('SOURCE_PRINCIPAL');
    const token = window.requirePageTokenClient();
    if (!token) throw Error('SOURCE_SESSION');
    const body = new URLSearchParams({video_id: String(row.ID), page_token: token, host: window.OWNER_CONTEXT_HOST || '', site: window.OWNER_CONTEXT_HOST || '', _token: window.CSRF_TOKEN || ''});
    const response = await fetch('/player/source', {method: 'POST', credentials: 'same-origin', cache: 'no-store', redirect: 'error', headers: {...window.sfEdgeHeaders(token), 'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8'}, body, signal: AbortSignal.timeout(20000)});
    if (!response.ok) {
      if (response.status === 429 || response.headers.has('retry-after')) {
        throw Object.assign(Error('SOURCE_WAIT'), {http_status: response.status,
          retry_after: (response.headers.get('retry-after') || '').slice(0, 80)});
      }
      if (response.status >= 500 && response.status < 600) throw Error('SOURCE_SERVER');
      throw Error('SOURCE_AUTHORIZATION');
    }
    const text = await response.text(); if (text.length > 262144) throw Error('SOURCE_SIZE');
    const data = JSON.parse(text)?.data, u = new URL(data?.video_url, location.origin);
    if (u.protocol !== 'https:' || u.username || u.password || u.port || u.hash || !(u.origin === location.origin && /^\/player\/redirect(?:\/|$)/.test(u.pathname) || players.has(u.hostname) && /^\/video\/[a-f0-9]{32}$/.test(u.pathname))) throw Error('SOURCE_PLAYER');
    if (target.epoch !== page.epoch) return false;
    window.openIframe(u.href, data.fireplayer_ad_control || null);
    return true;
  }
  async function inspect() {
    if (!target) return;
    if (!announced && (rootPage() || playerPage())) { announced = true; post('loaded'); }
    if (location.hostname === 'challenges.cloudflare.com') {
      // Observation only. The actual person taps the actual WebKit view.
      const check = document.querySelector('input[type="checkbox"]:not(:checked):not(:disabled),[role="checkbox"][aria-checked="false"]');
      if (!human && check?.getClientRects().length) { human = true; post('human'); }
      return;
    }
    if (bysePage()) {
      protect();
      // This is the provider's human-verification gate, not a media control.
      // Present the real document for the person; never click or solve it.
      const gate = document.querySelector('.captcha-gate__intro');
      if (gate?.getClientRects().length) {
        if (!human) { human = true; post('human'); }
        return;
      }
    }
    if (rootPage() && !busy && !failed && prepared !== target.epoch) {
      if (!target.movie && typeof window.renderEpisodes !== 'function' || target.movie && typeof window.fetchBootstrapOptions !== 'function') return;
      const requested = target;
      post('validated'); protect(); busy = true;
      try {
        if (!target.movie) {
          window.closePlayer?.();
          const select = [...document.querySelectorAll('select')].find(s => [...s.options].some(o => o.value === String(target.season)));
          if (select) select.value = String(target.season);
          window.renderEpisodes(target.season);
        }
        if (await principal(requested)) prepared = requested.epoch;
      } catch (error) {
        if (target.epoch === requested.epoch) {
          failed = true;
          const code = /^SOURCE_[A-Z_]+$/.test(error.message) ? error.message : 'SOURCE_PREPARATION';
          post('failure', code === 'SOURCE_WAIT'
            ? {code, http_status: error.http_status, retry_after: error.retry_after} : {code});
        }
      }
      finally { if (target.epoch === requested.epoch) busy = false; }
    }
    if (!playerPage() || sent === target.epoch || failed) return;
    const box = document.querySelector('.jwplayer[id]'), p = box && typeof window.jwplayer === 'function' && window.jwplayer(box.id);
    if (!p && target.kind !== 'c7') return;
    const config = p?.getConfig?.() || {}, item = p?.getPlaylistItem?.() || {}, name = config.title || document.title;
    const identity = /(\d+)\s*x\s*(\d+)/i.exec(name);
    const matches = bysePage() || (target.kind === 'c7' ? typeof document.title === 'string' && document.title.length < 512 && /\.(?:mp4|mkv|avi|mov|webm)\s*$/i.test(document.title) : normalize(name).includes(normalize(target.expectedTitle)) && (target.movie || identity && Number(identity[1]) === target.season && Number(identity[2]) === target.episode));
    if (!matches) return;
    const rows = (item.sources?.length ? item.sources : item.file ? [{file: item.file, type: 'hls'}] : config.sources || []).filter(v => allowedMedia(v.file));
    if (target.kind === 'c7') {
      // The official worker delivers the media bytes. A source URL alone is
      // not ready for native range reads until that worker controls this page.
      const worker = navigator.serviceWorker;
      if (!loaderReported) { loaderReported = true; post('loader', {supported: !!worker, controlled: !!worker?.controller}); }
      if (!worker) { failed = true; post('failure', {code: 'SOURCE_LOADER'}); return; }
      if (!worker.controller) return;
      if (!rows.length) {
        const active = c7VideoSource();
        if (active) rows.push(active);
      }
    }
    if (!rows.length) return;
    protect(); p?.pause?.(true); p?.setMute?.(true);
    // Use the provider's public ad API. No episode seeking or forged ad grant.
    if (typeof p?.skipAdBreak === 'function') setTimeout(() => { try { p.skipAdBreak(); } catch {} }, 0);
    const variants = rows.map((v,index) => {
      // Provider-only fragment metadata stays in this document. The native
      // transport sees an address; reads retain the provider's original input.
      const media = new URL(v.file, location.origin + location.pathname); media.hash = '';
      providerAddresses.set(media.href, v.file);
      const resource = 'media-'+index;
      providerResources.set(resource,v.file);
      return {url: media.href, resource, height: Number.parseInt(v.label) || 0, label: v.label || 'Automática', type: v.type || (media.pathname.includes('.m3u8') ? 'hls' : 'mp4')};
    }).sort((a, b) => b.height - a.height);
    sent = target.epoch; post('ready', {url: variants[0].url, variants, title: name, format: target.kind === 'c7' || variants[0].type === 'mp4' ? 'mp4' : 'hls'});
  }
  window.__bechiConfigureHosted = next => { target = window.__bechiHostedTarget = next; prepared = sent = ''; loaderReported = false; videoSelection = undefined; providerAddresses.clear(); providerResources.clear(); busy = false; human = false; failed = false; void inspect(); };
  window.__bechiReadHosted = async (url, range, binary = false, resource = null) => {
    if (!playerPage() || !allowedMedia(url) || sent !== target.epoch || range && !/^bytes=\d+-\d*$/.test(range)) throw Error('SOURCE_READ_CONTEXT');
    if (resource != null && (!/^media-[0-9]{1,2}$/.test(resource) || !providerResources.has(resource))) throw Error('SOURCE_READ_CONTEXT');
    const original = resource == null ? providerAddresses.get(url) || url : providerResources.get(resource);
    const controller = new AbortController(), timer = setTimeout(() => controller.abort(), 25000);
    try {
      const response = await fetch(original, {credentials: 'same-origin', cache: 'no-store', redirect: 'error', headers: range ? {Range: range} : {}, signal: controller.signal});
      if (![200, 206, 416].includes(response.status)) { await response.body?.cancel().catch(() => {}); return {status: response.status,
        provider_registered: providerAddresses.has(url), provider_metadata: (providerAddresses.get(url) || '').includes('#'),
        native_fetch: /\[native code\]/.test(String(window.fetch)),
        response_host: (() => { try { return new URL(response.url).hostname; } catch { return ''; } })()}; }
      const reader = response.body?.getReader(), chunks = []; let length = 0;
      if (reader) try { for (;;) { const part = await reader.read(); if (part.done) break; if ((length += part.value.length) > 16777216) throw Error('SOURCE_SIZE'); chunks.push(part.value); } } finally { await reader.cancel(); }
      const bytes = new Uint8Array(length); let offset = 0; for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
      if (binary) return {status: response.status, type: response.headers.get('content-type'), range: response.headers.get('content-range'), data: bytes.buffer};
      let text = ''; for (let i = 0; i < bytes.length; i += 32768) text += String.fromCharCode(...bytes.subarray(i, i + 32768));
      return {status: response.status, type: response.headers.get('content-type'), range: response.headers.get('content-range'), data: btoa(text)};
    } catch (error) {
      if (error?.message === 'SOURCE_SIZE') throw error;
      throw Error(error?.name === 'AbortError' ? 'SOURCE_READ_TIMEOUT' : 'SOURCE_READ_NETWORK');
    } finally { clearTimeout(timer); }
  };
  document.addEventListener('DOMContentLoaded', () => void inspect(), {once: true});
  setInterval(() => void inspect(), 500);
  void inspect();
})();

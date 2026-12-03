import Foundation

enum InjectedScripts {
    /// Native WebKit content blocking rules targeting known ad/telemetry endpoints
    /// while preserving YouTube Music media playback and Google authentication.
    static let adBlockContentRulesJSON = """
    [
      {
        "trigger": {
          "url-filter": "^https?://([^/]+\\\\.)?(doubleclick\\\\.net|googlesyndication\\\\.com|googleadservices\\\\.com|adservice\\\\.google\\\\.com)/",
          "resource-type": ["script", "raw", "image", "document", "media"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://music\\\\.youtube\\\\.com/(pagead|ptracking|api/stats/ads|get_midroll_info|youtubei/v1/log_event)",
          "resource-type": ["raw", "script", "image"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://www\\\\.youtube\\\\.com/(pagead|ptracking|api/stats/ads|get_midroll_info)",
          "resource-type": ["raw", "script", "image"]
        },
        "action": { "type": "block" }
      }
    ]
    """

    static func bridgeScript(initialConfigJSON: String) -> String {
        return """
        (function() {
          if (window.__YTM_DESKTOP_BOOTED__) return;
          if (!location.hostname.endsWith('music.youtube.com')) return;
          window.__YTM_DESKTOP_BOOTED__ = true;

          const state = {
            config: \(initialConfigJSON),
            wasMutedBeforeAd: null,
            lastPayloadKey: '',
            lastTimePush: 0,
            lastVideoId: '',
            lastLyricsText: '',
            lastAccountKey: '',
            lastRouteKey: '',
            lastUrlPath: '',
            lastPlaylistsKey: '',
            pendingBrowseId: ''
          };

          // =========================================================================
          // Spotify-Speed Dual Transport (XMLHttpRequest + fetch) Browse Pre-Cache
          // + Automatic Cover Thumbnail Pre-Warming for Instant Tab Switching!
          // =========================================================================
          const browseCache = new Map(); // key -> { text, status, contentType, ts }
          const inFlightPrefetch = new Set();
          const warmedImageUrls = new Set();
          const CACHE_MAX_ENTRIES = 64;
          const CACHE_STALE_MS = 60 * 1000;
          const CACHE_EXPIRE_MS = 5 * 60 * 1000;
          let capturedBrowseTemplate = null; // { url, headers, context }
          let didInitialPrefetch = false;

          function pruneBrowseCache() {
            while (browseCache.size > CACHE_MAX_ENTRIES) {
              const oldestKey = browseCache.keys().next().value;
              browseCache.delete(oldestKey);
            }
          }

          function invalidateUserBrowseCaches() {
            for (const key of Array.from(browseCache.keys())) {
              if (key.startsWith('VLLM|') || key.startsWith('FEmusic_library') || key.startsWith('FEmusic_liked') || key.startsWith('FEmusic_home|')) {
                browseCache.delete(key);
              }
            }
          }

          // Pre-warm first ~24 album/playlist cover thumbnails into WebKit's image cache
          function warmThumbnailsFromJsonText(jsonText) {
            if (!jsonText || jsonText.length < 200) return;
            const regex = /https:\\/\\/(?:lh3\\.googleusercontent\\.com|yt3\\.ggpht\\.com|i\\.ytimg\\.com)\\/[^"'\\\\\\s]+/g;
            let match;
            let count = 0;
            while ((match = regex.exec(jsonText)) !== null && count < 24) {
              const url = match[0];
              if (!warmedImageUrls.has(url)) {
                warmedImageUrls.add(url);
                count++;
                const img = new Image();
                img.decoding = 'async';
                img.src = url;
              }
            }
          }

          function storeBrowseCache(cacheKey, text, status, contentType) {
            if (!text || text.length < 200) return;
            browseCache.set(cacheKey, {
              text,
              status: status || 200,
              contentType: contentType || 'application/json; charset=UTF-8',
              ts: Date.now()
            });
            pruneBrowseCache();
            setTimeout(() => warmThumbnailsFromJsonText(text), 60);
          }

          function cloneHeadersToPlainObject(headers) {
            const out = {};
            if (!headers) return out;
            try {
              if (headers instanceof Headers) {
                headers.forEach((v, k) => { out[k] = v; });
              } else if (Array.isArray(headers)) {
                headers.forEach(([k, v]) => { out[k] = v; });
              } else {
                Object.assign(out, headers);
              }
            } catch (_) {}
            return out;
          }

          function captureTemplate(urlStr, headersObj, contextObj) {
            if (!urlStr || !contextObj) return;
            capturedBrowseTemplate = {
              url: urlStr,
              headers: Object.assign({ 'Content-Type': 'application/json' }, headersObj || {}),
              context: contextObj
            };
            if (!didInitialPrefetch) {
              didInitialPrefetch = true;
              setTimeout(runInitialTabPrefetch, 450);
            }
          }

          // 1) Intercept window.fetch
          const origFetch = window.fetch ? window.fetch.bind(window) : null;
          if (origFetch) {
            window.fetch = async function(input, init) {
              const urlStr = typeof input === 'string' ? input : (input && input.url ? input.url : '');
              const method = ((init && init.method) || (input && input.method) || 'GET').toUpperCase();

              if (method === 'POST' && (urlStr.includes('/youtubei/v1/like/') || urlStr.includes('/youtubei/v1/browse/edit_playlist'))) {
                invalidateUserBrowseCaches();
                return origFetch(input, init);
              }

              if (method === 'POST' && urlStr.includes('/youtubei/v1/browse')) {
                let rawBody = null;
                try {
                  if (init && typeof init.body === 'string') {
                    rawBody = init.body;
                  } else if (input instanceof Request) {
                    rawBody = await input.clone().text();
                  }
                } catch (_) {}

                if (rawBody) {
                  let parsed = null;
                  try { parsed = JSON.parse(rawBody); } catch (_) {}

                  if (parsed && parsed.context) {
                    const hdrs = cloneHeadersToPlainObject((init && init.headers) || (input instanceof Request ? input.headers : null));
                    captureTemplate(urlStr, hdrs, parsed.context);
                  }

                  if (parsed && parsed.browseId && !parsed.continuation) {
                    const cacheKey = `${parsed.browseId}|${parsed.params || ''}`;
                    const cached = browseCache.get(cacheKey);
                    const now = Date.now();

                    if (cached && (now - cached.ts) < CACHE_EXPIRE_MS) {
                      if ((now - cached.ts) > CACHE_STALE_MS && !inFlightPrefetch.has(cacheKey)) {
                        inFlightPrefetch.add(cacheKey);
                        origFetch(input, init).then(async resp => {
                          if (resp && resp.ok) {
                            const txt = await resp.text();
                            storeBrowseCache(cacheKey, txt, resp.status, resp.headers.get('content-type'));
                          }
                        }).catch(() => {}).finally(() => inFlightPrefetch.delete(cacheKey));
                      }
                      return new Response(cached.text, {
                        status: cached.status,
                        headers: { 'Content-Type': cached.contentType }
                      });
                    }

                    const resp = await origFetch(input, init);
                    if (resp && resp.ok) {
                      try {
                        const clone = resp.clone();
                        clone.text().then(txt => {
                          storeBrowseCache(cacheKey, txt, resp.status, resp.headers.get('content-type'));
                        }).catch(() => {});
                      } catch (_) {}
                    }
                    return resp;
                  }
                }
              }

              return origFetch(input, init);
            };
          }

          // 2) Intercept XMLHttpRequest (Google Closure XhrIo used extensively by ytmusic-app!)
          const OrigXHROpen = XMLHttpRequest.prototype.open;
          const OrigXHRSetHeader = XMLHttpRequest.prototype.setRequestHeader;
          const OrigXHRSend = XMLHttpRequest.prototype.send;

          XMLHttpRequest.prototype.open = function(method, url) {
            this.__ytmMethod = String(method || 'GET').toUpperCase();
            this.__ytmUrl = String(url || '');
            this.__ytmHeaders = {};
            return OrigXHROpen.apply(this, arguments);
          };

          XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
            if (this.__ytmHeaders && name) {
              this.__ytmHeaders[name] = value;
            }
            return OrigXHRSetHeader.apply(this, arguments);
          };

          XMLHttpRequest.prototype.send = function(body) {
            const urlStr = this.__ytmUrl || '';
            const method = this.__ytmMethod || 'GET';

            if (method === 'POST' && (urlStr.includes('/youtubei/v1/like/') || urlStr.includes('/youtubei/v1/browse/edit_playlist'))) {
              invalidateUserBrowseCaches();
              return OrigXHRSend.apply(this, arguments);
            }

            if (method === 'POST' && urlStr.includes('/youtubei/v1/browse') && typeof body === 'string') {
              let parsed = null;
              try { parsed = JSON.parse(body); } catch (_) {}

              if (parsed && parsed.context) {
                captureTemplate(urlStr, this.__ytmHeaders, parsed.context);
              }

              if (parsed && parsed.browseId && !parsed.continuation) {
                const cacheKey = `${parsed.browseId}|${parsed.params || ''}`;
                const cached = browseCache.get(cacheKey);
                const now = Date.now();

                if (cached && (now - cached.ts) < CACHE_EXPIRE_MS) {
                  // Stale-while-revalidate silently via fetch if older than 60s
                  if ((now - cached.ts) > CACHE_STALE_MS) {
                    prefetchBrowseId(parsed.browseId, parsed.params || '');
                  }

                  const xhr = this;
                  Object.defineProperty(xhr, 'readyState', { configurable: true, get: () => 4 });
                  Object.defineProperty(xhr, 'status', { configurable: true, get: () => cached.status });
                  Object.defineProperty(xhr, 'statusText', { configurable: true, get: () => 'OK' });
                  Object.defineProperty(xhr, 'responseURL', { configurable: true, get: () => urlStr });
                  Object.defineProperty(xhr, 'responseText', { configurable: true, get: () => cached.text });
                  Object.defineProperty(xhr, 'response', {
                    configurable: true,
                    get: () => {
                      if (xhr.responseType === 'json') {
                        try { return JSON.parse(cached.text); } catch (_) { return null; }
                      }
                      if (xhr.responseType === 'arraybuffer') {
                        try { return new TextEncoder().encode(cached.text).buffer; } catch (_) { return new ArrayBuffer(0); }
                      }
                      return cached.text;
                    }
                  });
                  xhr.getResponseHeader = (h) => (String(h || '').toLowerCase() === 'content-type' ? cached.contentType : null);
                  xhr.getAllResponseHeaders = () => `content-type: ${cached.contentType}\\r\\n`;

                  queueMicrotask(() => {
                    try {
                      // dispatchEvent automatically invokes both addEventListener handlers AND on* property callbacks
                      xhr.dispatchEvent(new Event('readystatechange'));
                      const len = cached.text.length;
                      xhr.dispatchEvent(new ProgressEvent('load', { loaded: len, total: len, lengthComputable: true }));
                      xhr.dispatchEvent(new ProgressEvent('loadend', { loaded: len, total: len, lengthComputable: true }));
                    } catch (_) {}
                  });
                  return;
                }

                // Cache miss: capture live response when XHR completes
                this.addEventListener('load', function() {
                  try {
                    if (this.status >= 200 && this.status < 300) {
                      const txt = typeof this.responseText === 'string' ? this.responseText : (this.response ? JSON.stringify(this.response) : '');
                      storeBrowseCache(cacheKey, txt, this.status, this.getResponseHeader('content-type'));
                    }
                  } catch (_) {}
                });
              }
            }

            return OrigXHRSend.apply(this, arguments);
          };

          async function computeSapisidHash() {
            try {
              const m = document.cookie.match(/(?:^|;\\s*)(?:__Secure-3PAPISID|SAPISID)=([^;]+)/);
              if (!m || !m[1] || !window.crypto || !window.crypto.subtle) return null;
              const ts = Math.floor(Date.now() / 1000);
              const raw = `${ts} ${m[1]} ${location.origin}`;
              const buf = await crypto.subtle.digest('SHA-1', new TextEncoder().encode(raw));
              const hex = Array.from(new Uint8Array(buf)).map(b => b.toString(16).padStart(2, '0')).join('');
              return `SAPISIDHASH ${ts}_${hex}`;
            } catch (_) {
              return null;
            }
          }

          async function bootstrapBrowseTemplateFromYtcfg() {
            if (capturedBrowseTemplate) return;
            try {
              const cfg = window.ytcfg;
              if (!cfg || typeof cfg.get !== 'function') return;
              const context = cfg.get('INNERTUBE_CONTEXT');
              if (!context) return;
              const apiKey = cfg.get('INNERTUBE_API_KEY') || '';
              const url = apiKey
                ? `${location.origin}/youtubei/v1/browse?key=${encodeURIComponent(apiKey)}&prettyPrint=false`
                : `${location.origin}/youtubei/v1/browse?prettyPrint=false`;
              const headers = {
                'Content-Type': 'application/json',
                'X-Origin': location.origin,
                'X-YouTube-Client-Name': String(cfg.get('INNERTUBE_CONTEXT_CLIENT_NAME') || 67),
                'X-YouTube-Client-Version': String(cfg.get('INNERTUBE_CLIENT_VERSION') || '')
              };
              const visitor = cfg.get('VISITOR_DATA');
              if (visitor) headers['X-Goog-Visitor-Id'] = visitor;
              const authUser = cfg.get('SESSION_INDEX');
              if (authUser !== undefined && authUser !== null) headers['X-Goog-AuthUser'] = String(authUser);
              const auth = await computeSapisidHash();
              if (auth) headers['Authorization'] = auth;

              captureTemplate(url, headers, context);
            } catch (_) {}
          }

          async function prefetchBrowseId(browseId, params) {
            if (!origFetch || !browseId) return;
            if (!capturedBrowseTemplate) {
              await bootstrapBrowseTemplateFromYtcfg();
            }
            if (!capturedBrowseTemplate) return;

            const p = params || '';
            const cacheKey = `${browseId}|${p}`;
            const existing = browseCache.get(cacheKey);
            if (existing && (Date.now() - existing.ts) < CACHE_STALE_MS) return;
            if (inFlightPrefetch.has(cacheKey)) return;

            inFlightPrefetch.add(cacheKey);
            try {
              const reqObj = {
                context: capturedBrowseTemplate.context,
                browseId: browseId
              };
              if (p) reqObj.params = p;

              // Refresh SAPISIDHASH so auth header stays fresh
              const headers = Object.assign({}, capturedBrowseTemplate.headers);
              const freshAuth = await computeSapisidHash();
              if (freshAuth) headers['Authorization'] = freshAuth;

              const resp = await origFetch(capturedBrowseTemplate.url, {
                method: 'POST',
                headers,
                credentials: 'include',
                body: JSON.stringify(reqObj)
              });
              if (resp && resp.ok) {
                const txt = await resp.text();
                storeBrowseCache(cacheKey, txt, resp.status, resp.headers.get('content-type'));
              }
            } catch (_) {
            } finally {
              inFlightPrefetch.delete(cacheKey);
            }
          }

          function runInitialTabPrefetch() {
            // Pre-cache all primary tabs in parallel immediately after boot so switching is instant!
            const targets = new Map([
              ['FEmusic_explore', ''],
              ['FEmusic_library_landing', ''],
              ['FEmusic_history', ''],
              ['FEmusic_home', '']
            ]);
            // Also pick up exact params from mounted guide entries if YouTube Music attaches any
            document.querySelectorAll('ytmusic-guide-entry-renderer, ytmusic-pivot-bar-item-renderer').forEach(entry => {
              try {
                const ep = (entry.data || entry.__data?.data)?.navigationEndpoint?.browseEndpoint;
                if (ep && ep.browseId && targets.has(ep.browseId)) {
                  targets.set(ep.browseId, ep.params || '');
                }
              } catch (_) {}
            });
            targets.forEach((params, bid) => {
              prefetchBrowseId(bid, params);
            });
          }

          // Keep background playback from being throttled when window is hidden
          try {
            Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
            Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
            document.addEventListener('visibilitychange', (e) => {
              e.stopImmediatePropagation();
            }, true);
          } catch (_) {}

          // Suppress generic browser right-click menu on non-input surfaces so it feels like a real macOS app
          document.addEventListener('contextmenu', (e) => {
            const tag = (e.target && e.target.tagName) ? e.target.tagName.toLowerCase() : '';
            if (tag === 'input' || tag === 'textarea' || (e.target && e.target.isContentEditable)) {
              return;
            }
            e.preventDefault();
          }, false);

          const STYLE_ID = '__ytm_desktop_style__';
          function ensureStyleElement() {
            let el = document.getElementById(STYLE_ID);
            if (!el) {
              el = document.createElement('style');
              el.id = STYLE_ID;
              (document.head || document.documentElement).appendChild(el);
            }
            return el;
          }

          function hexToRgba(hex, alpha) {
            const clean = (hex || '#F5384D').replace('#', '');
            if (clean.length !== 6) return `rgba(245, 56, 77, ${alpha})`;
            const r = parseInt(clean.slice(0, 2), 16) || 245;
            const g = parseInt(clean.slice(2, 4), 16) || 56;
            const b = parseInt(clean.slice(4, 6), 16) || 77;
            return `rgba(${r}, ${g}, ${b}, ${alpha})`;
          }

          function applyStyles() {
            const parts = [];
            const themeMode = state.config.themeMode || 'lightGlass';
            const isLight = themeMode === 'lightGlass';
            const isAurora = themeMode === 'auroraDark';
            const accent = state.config.dynamicColor ? (state.config.accentHex || '#F5384D') : '#F5384D';
            const secondary = state.config.dynamicColor ? (state.config.secondaryHex || '#6B5CE7') : '#6B5CE7';

            const baseBg = isLight ? '#F5F6FA' : (isAurora ? '#161825' : '#1B1C25');
            const ambientImage = isLight
              ? `radial-gradient(ellipse 68% 48% at 10% -6%, ${hexToRgba(accent, 0.16)} 0%, rgba(245, 246, 250, 0) 68%), radial-gradient(ellipse 62% 46% at 92% 4%, ${hexToRgba(secondary, 0.16)} 0%, rgba(245, 246, 250, 0) 68%), radial-gradient(ellipse 75% 45% at 50% 102%, ${hexToRgba(accent, 0.08)} 0%, rgba(245, 246, 250, 0) 70%), linear-gradient(180deg, #F7F8FC 0%, #F2F4FA 56%, #F6F7FB 100%)`
              : (isAurora
                ? `radial-gradient(ellipse 72% 52% at 12% -8%, ${hexToRgba(accent, 0.30)} 0%, rgba(22, 24, 37, 0) 68%), radial-gradient(ellipse 66% 50% at 92% 6%, ${hexToRgba(secondary, 0.28)} 0%, rgba(22, 24, 37, 0) 68%), radial-gradient(ellipse 70% 44% at 48% 106%, ${hexToRgba(accent, 0.14)} 0%, rgba(22, 24, 37, 0) 70%), linear-gradient(180deg, #1B1E30 0%, #161825 58%, #131520 100%)`
                : `radial-gradient(ellipse 70% 42% at 50% -12%, ${hexToRgba(accent, 0.14)} 0%, rgba(27, 28, 37, 0) 70%), linear-gradient(180deg, #1E202C 0%, #191A23 100%)`);

            if (state.config.polishDarkUI || state.config.yesPlayTheme) {
              if (isLight) {
                parts.push(`
                  :root, html, body, ytmusic-app, ytmusic-app-layout {
                    color-scheme: light !important;
                    --ytm-accent: ${accent};
                    --ytm-canvas: ${baseBg};
                    --ytmusic-background: transparent !important;
                    --ytmusic-color-black4: transparent !important;
                    --ytmusic-color-blackpure: transparent !important;
                    --ytmusic-color-black3: rgba(255, 255, 255, 0.78) !important;
                    --ytmusic-color-black2: rgba(255, 255, 255, 0.86) !important;
                    --ytmusic-color-black1: #FFFFFF !important;
                    --ytmusic-brand-background-solid: #FFFFFF !important;
                    --ytmusic-static-brand-black: #F5F6FA !important;
                    --ytmusic-guide-background: transparent !important;
                    --ytmusic-top-bar-background: transparent !important;
                    --ytmusic-player-page-background: #F5F6FA !important;
                    --ytmusic-general-background-a: rgba(255, 255, 255, 0.76) !important;
                    --ytmusic-general-background-b: transparent !important;
                    --ytmusic-general-background-c: transparent !important;
                    --ytmusic-nav-bar-background: transparent !important;
                    --ytmusic-search-background: transparent !important;
                    --yt-spec-base-background: transparent !important;
                    --yt-spec-raised-background: rgba(255, 255, 255, 0.90) !important;
                    --yt-spec-brand-background-solid: #FFFFFF !important;
                    --yt-spec-brand-background-primary: transparent !important;
                    --yt-spec-brand-background-secondary: transparent !important;
                    --yt-spec-general-background-a: transparent !important;
                    --yt-spec-general-background-b: transparent !important;
                    --yt-spec-general-background-c: transparent !important;

                    --ytmusic-text-primary: #16171F !important;
                    --ytmusic-text-secondary: #5A5E72 !important;
                    --ytmusic-text-disabled: #9599AA !important;
                    --ytmusic-text-primary-inverse: #FFFFFF !important;
                    --ytmusic-color-white1: #16171F !important;
                    --ytmusic-color-white1-alpha95: rgba(22, 23, 31, 0.94) !important;
                    --ytmusic-color-white1-alpha70: rgba(22, 23, 31, 0.68) !important;
                    --ytmusic-color-white1-alpha50: rgba(22, 23, 31, 0.50) !important;
                    --ytmusic-color-white1-alpha30: rgba(22, 23, 31, 0.24) !important;
                    --ytmusic-color-white1-alpha25: rgba(22, 23, 31, 0.16) !important;
                    --ytmusic-color-white1-alpha20: rgba(22, 23, 31, 0.12) !important;
                    --ytmusic-color-white1-alpha15: rgba(22, 23, 31, 0.08) !important;
                    --ytmusic-color-white1-alpha10: rgba(22, 23, 31, 0.06) !important;
                    --ytmusic-color-white-opacity-0-05: rgba(22, 23, 31, 0.04) !important;
                    --ytmusic-color-white-opacity-0-5: rgba(22, 23, 31, 0.48) !important;
                    --ytmusic-color-grey2: #5A5E72 !important;
                    --ytmusic-color-grey3: #6D7185 !important;
                    --ytmusic-color-grey4: #84889B !important;
                    --ytmusic-color-grey5: #9CA0B2 !important;
                    --yt-spec-text-primary: #16171F !important;
                    --yt-spec-text-secondary: #5A5E72 !important;
                    --yt-spec-icon-active-other: #16171F !important;
                    --yt-spec-icon-inactive: #5A5E72 !important;
                    --yt-endpoint-color: #16171F !important;
                    --yt-endpoint-hover-color: ${accent} !important;
                    --yt-endpoint-visited-color: #16171F !important;
                    --ytmusic-menu-renderer-overflow-button-color: #45495C !important;
                    --ytmusic-icon-inactive: #5A5E72 !important;
                    --ytmusic-badge-chip-background: rgba(255, 255, 255, 0.80) !important;
                    --ytmusic-explore-chip-background: rgba(255, 255, 255, 0.82) !important;
                    --ytmusic-menu-popup-background: rgba(255, 255, 255, 0.96) !important;
                    --ytmusic-dropdown-background: rgba(255, 255, 255, 0.96) !important;
                    --ytmusic-dialog-background-color: rgba(255, 255, 255, 0.98) !important;
                    --ytmusic-dropdown-item-hover-background: rgba(22, 23, 31, 0.06) !important;
                    --ytmusic-two-column-browse-results-description-color: #525668 !important;
                  }
                `);
              } else {
                parts.push(`
                  :root, html, body, ytmusic-app, ytmusic-app-layout {
                    color-scheme: dark !important;
                    --ytm-accent: ${accent};
                    --ytm-canvas: ${baseBg};
                    --ytmusic-background: transparent !important;
                    --ytmusic-color-black4: transparent !important;
                    --ytmusic-color-blackpure: transparent !important;
                    --ytmusic-color-black3: rgba(255, 255, 255, 0.05) !important;
                    --ytmusic-color-black2: rgba(255, 255, 255, 0.07) !important;
                    --ytmusic-color-black1: rgba(34, 37, 54, 0.92) !important;
                    --ytmusic-brand-background-solid: ${baseBg} !important;
                    --ytmusic-static-brand-black: ${baseBg} !important;
                    --ytmusic-guide-background: transparent !important;
                    --ytmusic-top-bar-background: transparent !important;
                    --ytmusic-player-page-background: ${baseBg} !important;
                    --yt-spec-base-background: transparent !important;
                    --yt-spec-raised-background: rgba(255, 255, 255, 0.07) !important;
                    --yt-spec-brand-background-solid: ${baseBg} !important;
                    --yt-spec-brand-background-primary: transparent !important;
                    --yt-spec-brand-background-secondary: transparent !important;
                    --yt-spec-general-background-a: transparent !important;
                    --yt-spec-general-background-b: transparent !important;
                    --yt-spec-general-background-c: transparent !important;
                    --ytmusic-general-background-a: transparent !important;
                    --ytmusic-general-background-b: transparent !important;
                    --ytmusic-general-background-c: transparent !important;
                    --ytmusic-nav-bar-background: transparent !important;
                    --ytmusic-search-background: transparent !important;
                  }
                `);
              }

              parts.push(`
                html, body {
                  background-color: ${baseBg} !important;
                  background-image: ${ambientImage} !important;
                  background-attachment: fixed !important;
                  background-size: 100% 100% !important;
                  background-repeat: no-repeat !important;
                  color: ${isLight ? '#16171F' : '#FFFFFF'} !important;
                  font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Hiragino Sans GB", sans-serif !important;
                  overscroll-behavior-y: none;
                }
                ytmusic-app, ytmusic-app-layout {
                  background: transparent !important;
                  background-color: transparent !important;
                }
                ytmusic-app, ytmusic-browse-response, ytmusic-two-row-item-renderer, ytmusic-responsive-list-item-renderer {
                  -webkit-user-select: none;
                  user-select: none;
                }
                input, textarea, [contenteditable="true"] {
                  -webkit-user-select: text !important;
                  user-select: text !important;
                }
                img, a {
                  -webkit-user-drag: none !important;
                }
                ::-webkit-scrollbar {
                  width: 7px;
                  height: 7px;
                }
                ::-webkit-scrollbar-track {
                  background: transparent;
                }
                ::-webkit-scrollbar-thumb {
                  background: ${isLight ? 'rgba(22, 23, 31, 0.18)' : 'rgba(255, 255, 255, 0.22)'};
                  border-radius: 4px;
                }
                ::-webkit-scrollbar-thumb:hover {
                  background: ${isLight ? 'rgba(22, 23, 31, 0.34)' : 'rgba(255, 255, 255, 0.38)'};
                }
              `);
            }

            if (state.config.yesPlayTheme) {
              parts.push(`
                /* Zero out all web chrome dimensions globally so every page expands to full width cleanly */
                :root, html, ytmusic-app, ytmusic-app-layout, ytmusic-browse-response, ytmusic-search-page {
                  --ytmusic-nav-bar-height: 0px !important;
                  --ytmusic-guide-width: 0px !important;
                  --ytmusic-mini-guide-width: 0px !important;
                  --ytmusic-player-bar-height: 0px !important;
                  --ytmusic-content-width: 100% !important;
                  --ytmusic-content-horizontal-padding: 24px !important;
                  --ytmusic-browse-response-horizontal-margin: 24px !important;
                }

                /* Keep nav bar & guide mounted offscreen so SPA router & playlist list stay live in DOM */
                ytmusic-nav-bar {
                  position: fixed !important;
                  top: -9999px !important;
                  left: -9999px !important;
                  height: 0px !important;
                  opacity: 0 !important;
                  pointer-events: none !important;
                  overflow: hidden !important;
                  border: none !important;
                }

                /* Hide ONLY pure chrome backdrop/spacer divs (NEVER .background-gradient which wraps #content-wrapper!) */
                #nav-bar-spacer,
                .nav-bar-spacer,
                #nav-bar-background,
                .nav-bar-background,
                #nav-bar-divider,
                .nav-bar-divider,
                #mini-guide-background,
                .mini-guide-background,
                #player-bar-background,
                #background.ytmusic-app-layout,
                #background.immersive-background.ytmusic-browse-response,
                ytmusic-browse-response > #background.immersive-background {
                  display: none !important;
                  height: 0px !important;
                  opacity: 0 !important;
                }

                /* .background-gradient WRAPS #content-wrapper in ytmusic-browse-response: keep it visible, only strip its dark gradient */
                .background-gradient.ytmusic-browse-response,
                .background-gradient.ytmusic-app-layout,
                ytmusic-browse-response > .background-gradient {
                  display: block !important;
                  background: transparent !important;
                  background-image: none !important;
                }

                ytmusic-browse-response #content-wrapper {
                  padding-bottom: 120px !important;
                }

                #guide-wrapper,
                #mini-guide,
                tp-yt-app-drawer#guide {
                  position: fixed !important;
                  left: -9999px !important;
                  top: 0px !important;
                  width: 0px !important;
                  height: 0px !important;
                  opacity: 0 !important;
                  pointer-events: none !important;
                  overflow: hidden !important;
                }
                tp-yt-app-drawer#guide #scrim {
                  display: none !important;
                }

                /* Keep ytmusic-player-bar mounted in DOM so playback buttons remain clickable via JS */
                ytmusic-player-bar {
                  visibility: hidden !important;
                  opacity: 0 !important;
                  pointer-events: none !important;
                  height: 0px !important;
                  min-height: 0px !important;
                  max-height: 0px !important;
                  overflow: hidden !important;
                  border: none !important;
                }

                /* Transparent page shells so the seamless luminous aurora canvas flows behind EVERY single page */
                ytmusic-app-layout,
                ytmusic-app-layout[guide-persistent-and-open] > #content,
                ytmusic-app-layout > #content {
                  margin-left: 0px !important;
                  margin-right: 0px !important;
                  padding-left: 0px !important;
                  padding-right: 0px !important;
                  padding-top: 0px !important;
                  padding-bottom: 0px !important;
                  width: 100% !important;
                  max-width: none !important;
                  background: transparent !important;
                  background-color: transparent !important;
                }

                #browse-page,
                ytmusic-browse-response,
                ytmusic-search-page,
                ytmusic-tabbed-search-results-renderer {
                  margin-left: 0px !important;
                  margin-right: 0px !important;
                  padding-left: 0px !important;
                  padding-right: 0px !important;
                  padding-top: 56px !important;
                  padding-bottom: 120px !important;
                  width: 100% !important;
                  max-width: none !important;
                  box-sizing: border-box !important;
                  background: transparent !important;
                  background-color: transparent !important;
                }

                /* Strip hardcoded black backgrounds from EVERY sub-page header, tabs bar, and sticky container */
                ytmusic-browse-response #header,
                ytmusic-browse-response .header,
                ytmusic-browse-response #header-group,
                ytmusic-header-renderer,
                ytmusic-visual-header-renderer,
                ytmusic-detail-header-renderer,
                ytmusic-responsive-header-renderer,
                ytmusic-immersive-header-renderer,
                ytmusic-item-section-tabbed-header-renderer,
                ytmusic-tabs,
                ytmusic-tabs .tab-container,
                ytmusic-tabbed-search-results-renderer #tabs,
                ytmusic-tabbed-search-results-renderer .tab-container,
                ytmusic-search-page #header,
                ytmusic-section-list-renderer #header,
                ytmusic-chip-cloud-renderer,
                tp-yt-paper-tabs,
                #chip-bar-background,
                .chip-bar-background,
                .header.ytmusic-item-section-tabbed-header-renderer {
                  position: relative !important;
                  top: auto !important;
                  margin-top: 0px !important;
                  background: transparent !important;
                  background-color: transparent !important;
                  border-bottom-color: ${isLight ? 'rgba(22, 23, 31, 0.08)' : 'rgba(255, 255, 255, 0.10)'} !important;
                  box-shadow: none !important;
                }

                /* Clean symmetric full-width content margins */
                ytmusic-browse-response #contents.ytmusic-browse-response,
                ytmusic-section-list-renderer,
                ytmusic-section-list-renderer #contents.ytmusic-section-list-renderer,
                ytmusic-section-list-renderer #header.ytmusic-section-list-renderer,
                ytmusic-search-page #contents.ytmusic-search-page,
                ytmusic-tabbed-search-results-renderer #contents {
                  width: auto !important;
                  max-width: none !important;
                  margin-left: 0px !important;
                  margin-right: 0px !important;
                  padding-left: 24px !important;
                  padding-right: 24px !important;
                  box-sizing: border-box !important;
                  background: transparent !important;
                }

                ytmusic-browse-response #contents.ytmusic-browse-response ytmusic-section-list-renderer,
                ytmusic-section-list-renderer #contents.ytmusic-section-list-renderer ytmusic-section-list-renderer,
                ytmusic-search-page #contents.ytmusic-search-page ytmusic-section-list-renderer {
                  padding-left: 0px !important;
                  padding-right: 0px !important;
                }

                ytmusic-carousel-shelf-renderer,
                ytmusic-shelf-renderer,
                ytmusic-grid-renderer,
                ytmusic-music-carousel-shelf-renderer,
                ytmusic-two-column-browse-results-renderer,
                ytmusic-two-column-browse-results-renderer #primary,
                ytmusic-two-column-browse-results-renderer #secondary {
                  width: 100% !important;
                  max-width: none !important;
                  margin-top: 8px !important;
                  background: transparent !important;
                }
                ytmusic-carousel-shelf-renderer #items.ytmusic-carousel,
                ytmusic-carousel #items.ytmusic-carousel {
                  padding-right: 24px !important;
                }

                ytmusic-item-thumbnail-overlay-renderer:not([play-button-state="playing"]):not([play-button-state="paused"]) #background.ytmusic-item-thumbnail-overlay-renderer {
                  background: linear-gradient(180deg, rgba(0, 0, 0, 0.04) 0%, rgba(0, 0, 0, 0.0) 50%, rgba(0, 0, 0, 0.16) 100%) !important;
                }
                ytmusic-two-row-item-renderer:hover ytmusic-item-thumbnail-overlay-renderer #background.ytmusic-item-thumbnail-overlay-renderer {
                  background: rgba(0, 0, 0, 0.30) !important;
                }

                /* Up Next queue / MV player page with the exact same luminous backdrop */
                ytmusic-player-page#player-page {
                  top: 0px !important;
                  left: 0px !important;
                  width: 100% !important;
                  height: 100vh !important;
                  padding-top: 60px !important;
                  padding-bottom: 112px !important;
                  box-sizing: border-box !important;
                  background-color: ${baseBg} !important;
                  background-image: ${ambientImage} !important;
                }

                /* Crisp rounded cards & thumbnails with airy depth shadows */
                ytmusic-two-row-item-renderer .image-wrapper,
                ytmusic-two-row-item-renderer ytmusic-thumbnail-renderer,
                ytmusic-responsive-list-item-renderer ytmusic-thumbnail-renderer,
                ytmusic-detail-header-renderer ytmusic-thumbnail-renderer,
                ytmusic-responsive-header-renderer ytmusic-thumbnail-renderer {
                  border-radius: 14px !important;
                  overflow: hidden !important;
                }
                ytmusic-two-row-item-renderer .image-wrapper {
                  box-shadow: ${isLight ? '0 6px 20px rgba(22, 28, 52, 0.11)' : '0 8px 22px rgba(0, 0, 0, 0.28)'} !important;
                  transition: box-shadow 0.22s ease !important;
                }
                ytmusic-two-row-item-renderer {
                  transition: transform 0.22s cubic-bezier(0.2, 0.8, 0.2, 1) !important;
                }
                ytmusic-two-row-item-renderer:hover {
                  transform: translateY(-2px) !important;
                }
                ytmusic-two-row-item-renderer:hover .image-wrapper {
                  box-shadow: ${isLight ? '0 14px 30px rgba(22, 28, 52, 0.18)' : '0 14px 30px rgba(0, 0, 0, 0.44)'} !important;
                }

                /* Song list rows */
                ytmusic-responsive-list-item-renderer {
                  border-radius: 11px !important;
                  padding-left: 10px !important;
                  padding-right: 10px !important;
                  margin-bottom: 2px !important;
                  border-bottom: none !important;
                  transition: background-color 0.16s ease !important;
                }
                ytmusic-responsive-list-item-renderer:hover {
                  background-color: ${isLight ? 'rgba(255, 255, 255, 0.72)' : 'rgba(255, 255, 255, 0.08)'} !important;
                }
                ytmusic-responsive-list-item-renderer[play-button-state="playing"],
                ytmusic-responsive-list-item-renderer[play-button-state="paused"] {
                  background-color: ${hexToRgba(accent, isLight ? 0.13 : 0.20)} !important;
                }

                /* Category chips */
                ytmusic-chip-cloud-chip-renderer .gradient-box.ytmusic-chip-cloud-chip-renderer,
                ytmusic-chip-cloud-chip-renderer[chip-style] a.ytmusic-chip-cloud-chip-renderer,
                ytmusic-chip-cloud-chip-renderer a.ytmusic-chip-cloud-chip-renderer {
                  border-radius: 999px !important;
                  background: ${isLight ? 'rgba(255, 255, 255, 0.84)' : 'rgba(255, 255, 255, 0.09)'} !important;
                  color: ${isLight ? '#1B1D29' : '#FFFFFF'} !important;
                  border: 1px solid ${isLight ? 'rgba(22, 23, 31, 0.08)' : 'rgba(255, 255, 255, 0.14)'} !important;
                  box-shadow: ${isLight ? '0 2px 8px rgba(22, 28, 52, 0.06)' : 'none'} !important;
                  transition: background 0.18s ease, transform 0.16s ease !important;
                }
                ytmusic-chip-cloud-chip-renderer .gradient-box.ytmusic-chip-cloud-chip-renderer {
                  border: none !important;
                  box-shadow: none !important;
                  background: transparent !important;
                }
                ytmusic-chip-cloud-chip-renderer[chip-style] a.ytmusic-chip-cloud-chip-renderer:hover,
                ytmusic-chip-cloud-chip-renderer a.ytmusic-chip-cloud-chip-renderer:hover {
                  background: ${isLight ? '#FFFFFF' : 'rgba(255, 255, 255, 0.17)'} !important;
                }
                ytmusic-chip-cloud-chip-renderer[is-selected] a.ytmusic-chip-cloud-chip-renderer {
                  background: ${accent} !important;
                  color: #FFFFFF !important;
                  border-color: transparent !important;
                }
                ytmusic-chip-cloud-chip-renderer[is-selected] a.ytmusic-chip-cloud-chip-renderer yt-formatted-string {
                  color: #FFFFFF !important;
                }

                /* Explore category tiles */
                ytmusic-navigation-button-renderer button.ytmusic-navigation-button-renderer {
                  border-radius: 14px !important;
                  background: ${isLight ? 'rgba(255, 255, 255, 0.82)' : 'rgba(255, 255, 255, 0.08)'} !important;
                  border: 1px solid ${isLight ? 'rgba(22, 23, 31, 0.07)' : 'rgba(255, 255, 255, 0.11)'} !important;
                  box-shadow: ${isLight ? '0 4px 14px rgba(22, 28, 52, 0.06)' : 'none'} !important;
                  transition: background 0.18s ease, transform 0.18s ease !important;
                }
                ytmusic-navigation-button-renderer button.ytmusic-navigation-button-renderer:hover {
                  background: ${isLight ? '#FFFFFF' : 'rgba(255, 255, 255, 0.14)'} !important;
                  transform: translateY(-1px) !important;
                }

                ytmusic-carousel-shelf-basic-header-renderer .title.ytmusic-carousel-shelf-basic-header-renderer,
                .header.ytmusic-shelf-renderer .title {
                  font-weight: 700 !important;
                  letter-spacing: -0.02em !important;
                }

                /* Context menus & popups */
                tp-yt-paper-listbox,
                ytmusic-menu-popup-renderer {
                  border-radius: 14px !important;
                  background: ${isLight ? 'rgba(255, 255, 255, 0.96)' : 'rgba(28, 30, 44, 0.96)'} !important;
                  border: 1px solid ${isLight ? 'rgba(22, 23, 31, 0.10)' : 'rgba(255, 255, 255, 0.14)'} !important;
                  box-shadow: ${isLight ? '0 16px 38px rgba(22, 28, 52, 0.16)' : '0 18px 42px rgba(0, 0, 0, 0.50)'} !important;
                }
              `);

              // Dedicated crisp Light Glass overrides so every YouTube Music text/icon/button stays high-contrast
              if (isLight) {
                parts.push(`
                  ytmusic-app yt-formatted-string,
                  ytmusic-app .title,
                  ytmusic-app a.yt-simple-endpoint,
                  ytmusic-navigation-button-renderer yt-formatted-string,
                  ytmusic-carousel-shelf-basic-header-renderer .title,
                  ytmusic-detail-header-renderer .title,
                  ytmusic-responsive-header-renderer .title,
                  ytmusic-background-promo-renderer .promo-title {
                    color: #16171F !important;
                  }
                  ytmusic-app .subtitle,
                  ytmusic-app .subtitle yt-formatted-string,
                  ytmusic-app .subtitle a,
                  ytmusic-app .byline,
                  ytmusic-app .strapline,
                  ytmusic-app .secondary-flex-columns yt-formatted-string,
                  ytmusic-app .secondary-flex-columns a,
                  ytmusic-responsive-list-item-renderer .fixed-column,
                  ytmusic-background-promo-renderer .promo-body-text {
                    color: #5A5E72 !important;
                  }
                  ytmusic-app yt-icon,
                  ytmusic-navigation-button-renderer yt-icon,
                  ytmusic-menu-renderer yt-icon,
                  ytmusic-menu-navigation-item-renderer yt-icon,
                  ytmusic-menu-service-item-renderer yt-icon {
                    color: #3A3E52 !important;
                    fill: #3A3E52 !important;
                  }

                  /* Protect white play buttons & text overlaid on top of dark album covers & artist hero photos */
                  ytmusic-item-thumbnail-overlay-renderer,
                  ytmusic-play-button-renderer,
                  ytmusic-immersive-header-renderer .content-container-wrapper {
                    --ytmusic-color-white1: #FFFFFF !important;
                    --ytmusic-overlay-text-primary: #FFFFFF !important;
                  }
                  ytmusic-item-thumbnail-overlay-renderer yt-icon,
                  ytmusic-item-thumbnail-overlay-renderer svg,
                  ytmusic-play-button-renderer yt-icon,
                  ytmusic-play-button-renderer svg,
                  ytmusic-immersive-header-renderer .title,
                  ytmusic-immersive-header-renderer yt-formatted-string {
                    color: #FFFFFF !important;
                    fill: #FFFFFF !important;
                  }

                  /* Carousel next/previous chevron buttons */
                  ytmusic-carousel-shelf-renderer .next-items-button,
                  ytmusic-carousel-shelf-renderer .previous-items-button,
                  ytmusic-carousel .next-items-button,
                  ytmusic-carousel .previous-items-button {
                    background: rgba(255, 255, 255, 0.90) !important;
                    border: 1px solid rgba(22, 23, 31, 0.10) !important;
                    box-shadow: 0 4px 12px rgba(22, 28, 52, 0.12) !important;
                  }

                  /* Buttons ("更多" / "播放全部" / Play / Shuffle / Sign in) */
                  ytmusic-app yt-button-shape button,
                  ytmusic-app yt-button-shape a,
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--outline,
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--tonal,
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--text,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--outline,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--tonal,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--text {
                    background: rgba(255, 255, 255, 0.84) !important;
                    color: #16171F !important;
                    border-color: rgba(22, 23, 31, 0.14) !important;
                  }
                  ytmusic-app yt-button-shape button:hover,
                  ytmusic-app yt-button-shape a:hover {
                    background: #FFFFFF !important;
                  }
                  ytmusic-app yt-button-shape .yt-spec-button-shape-next__button-text-content {
                    color: #16171F !important;
                  }
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--filled,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--filled,
                  .yt-spec-button-shape-next--call-to-action.yt-spec-button-shape-next--filled {
                    background: ${accent} !important;
                    color: #FFFFFF !important;
                    border-color: transparent !important;
                  }
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--filled yt-icon,
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--filled span,
                  .yt-spec-button-shape-next--mono.yt-spec-button-shape-next--filled .yt-spec-button-shape-next__button-text-content,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--filled yt-icon,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--filled span,
                  .yt-spec-button-shape-next--overlay.yt-spec-button-shape-next--filled .yt-spec-button-shape-next__button-text-content,
                  .yt-spec-button-shape-next--call-to-action.yt-spec-button-shape-next--filled span,
                  .yt-spec-button-shape-next--call-to-action.yt-spec-button-shape-next--filled .yt-spec-button-shape-next__button-text-content {
                    color: #FFFFFF !important;
                    fill: #FFFFFF !important;
                  }
                  /* Icon-only action buttons (e.g. 3-dots menu, like/dislike) stay transparent with dark icon */
                  ytmusic-app .yt-spec-button-shape-next--icon-button,
                  ytmusic-app .yt-spec-button-shape-next--icon-only-default {
                    background: transparent !important;
                    border-color: transparent !important;
                    color: #3A3E52 !important;
                  }
                  ytmusic-app .yt-spec-button-shape-next--icon-button:hover,
                  ytmusic-app .yt-spec-button-shape-next--icon-only-default:hover {
                    background: rgba(22, 23, 31, 0.07) !important;
                  }

                  /* Tabs (Search / Library / Queue) */
                  tp-yt-paper-tab,
                  .tab-header.ytmusic-player-page {
                    color: #5A5E72 !important;
                  }
                  tp-yt-paper-tab.iron-selected,
                  .tab-header.ytmusic-player-page[selected] {
                    color: #16171F !important;
                    border-bottom-color: ${accent} !important;
                  }
                  ytmusic-card-shelf-renderer {
                    background: rgba(255, 255, 255, 0.72) !important;
                    border-radius: 16px !important;
                    border: 1px solid rgba(22, 23, 31, 0.07) !important;
                    padding: 16px !important;
                  }
                `);
              }
            }

            if (state.config.hideUpgradesAndPromo) {
              parts.push(`
                ytmusic-mealbar-promo-renderer,
                ytmusic-statement-banner-renderer,
                ytmusic-pivot-bar-item-renderer[tab-id="SPunlimited"],
                ytmusic-guide-entry-renderer:has(a[href*="music_premium"]),
                .ytmusic-mealbar-promo-renderer,
                ytd-banner-promo-renderer,
                .ytp-ad-overlay-container,
                .ytp-ad-message-container {
                  display: none !important;
                }
              `);
            }
            ensureStyleElement().textContent = parts.join('\\n');
            requestAnimationFrame(() => window.dispatchEvent(new Event('resize')));
          }

          function cleanupOrphanedBackdrops() {
            if (state.config.hideUpgradesAndPromo) {
              const promoDialogs = document.querySelectorAll('tp-yt-paper-dialog');
              promoDialogs.forEach(dialog => {
                if (dialog.querySelector('ytmusic-mealbar-promo-renderer, ytmusic-upsell-dialog-renderer')) {
                  try {
                    if (typeof dialog.close === 'function') dialog.close();
                  } catch (_) {}
                  dialog.removeAttribute('opened');
                  dialog.style.display = 'none';
                }
              });
            }

            const backdrops = document.querySelectorAll('tp-yt-iron-overlay-backdrop');
            if (backdrops.length > 0) {
              const dialogs = Array.from(document.querySelectorAll('tp-yt-paper-dialog, ytmusic-dialog'));
              const hasVisibleDialog = dialogs.some(d => {
                const style = getComputedStyle(d);
                return style.display !== 'none' && style.visibility !== 'hidden' && d.offsetWidth > 0 && d.offsetHeight > 0;
              });
              if (!hasVisibleDialog) {
                backdrops.forEach(bd => {
                  bd.classList.remove('opened');
                  bd.removeAttribute('opened');
                  bd.style.display = 'none';
                  bd.style.opacity = '0';
                  bd.style.pointerEvents = 'none';
                });
              }
            }
          }

          function getVideo() {
            return document.querySelector('video.video-stream') || document.querySelector('video');
          }

          function getPlayer() {
            return document.getElementById('movie_player');
          }

          function clickInteractive(el) {
            if (!el) return false;
            const inner = el.querySelector('button, a');
            if (inner) {
              inner.click();
              return true;
            }
            el.click();
            return true;
          }

          function postToNative(type, payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ytmBridge) {
                window.webkit.messageHandlers.ytmBridge.postMessage({ type, payload });
              }
            } catch (_) {}
          }

          function pushRouteState(forceBrowseId) {
            const path = location.pathname || '/';
            const search = location.search || '';
            const fullPath = `${path}${search}`;
            const pathChanged = fullPath !== state.lastUrlPath;
            if (pathChanged) {
              state.lastUrlPath = fullPath;
              postToNative('navState', { loading: false });
            }
            const bid = forceBrowseId || state.pendingBrowseId || '';
            const key = `${fullPath}|${bid}`;
            if (key !== state.lastRouteKey) {
              state.lastRouteKey = key;
              postToNative('route', { path, search, browseId: bid });
            }
          }

          // Scrape ONLY real mounted user playlists (including Liked Music VLLM when logged in)
          function scrapeUserPlaylists() {
            const entries = document.querySelectorAll('ytmusic-guide-entry-renderer');
            const items = [];
            const seen = new Set();

            entries.forEach(entry => {
              try {
                const data = entry.data || entry.__data?.data;
                const ep = data?.navigationEndpoint?.browseEndpoint;
                const browseId = ep?.browseId || '';
                if (!browseId || !browseId.startsWith('VL')) return;
                if (seen.has(browseId)) return;
                seen.add(browseId);

                const titleEl = entry.querySelector('.title');
                const subEl = entry.querySelector('.subtitle');
                const title = (data?.formattedTitle?.runs?.map(r => r.text).join('') || titleEl?.textContent || '').trim();
                const subtitle = (data?.formattedSubtitle?.runs?.map(r => r.text).join('') || subEl?.textContent || '').trim();
                if (!title) return;

                const listId = browseId.slice(2);
                items.push({
                  id: browseId,
                  title,
                  subtitle,
                  browseId,
                  path: `/playlist?list=${listId}`
                });
              } catch (_) {}
            });

            const key = items.map(i => `${i.id}:${i.title}`).join('|');
            if (key !== state.lastPlaylistsKey) {
              state.lastPlaylistsKey = key;
              postToNative('playlists', { items });
              // Pre-cache top 3 user playlists right away so clicking them is instant too!
              items.slice(0, 3).forEach((pl, idx) => {
                setTimeout(() => prefetchBrowseId(pl.browseId), 600 + idx * 280);
              });
            }
          }

          function dispatchSpaEndpoint(endpoint) {
            const app = document.querySelector('ytmusic-app');
            if (!app) return false;

            try {
              const ev = new CustomEvent('yt-navigate', {
                bubbles: true,
                composed: true,
                detail: { endpoint }
              });
              app.dispatchEvent(ev);
              setTimeout(() => pushRouteState(), 140);
              return true;
            } catch (_) {
              return false;
            }
          }

          function spaNavigateBrowse(path, browseId) {
            const currentFull = (location.pathname || '/') + (location.search || '');
            const appLayout = document.querySelector('ytmusic-app-layout');
            const isQueueOpen = !!(appLayout && appLayout.hasAttribute('player-page-open'));
            if (path && currentFull === path && !isQueueOpen) {
              window.scrollTo({ top: 0, behavior: 'smooth' });
              postToNative('navState', { loading: false });
              pushRouteState(browseId);
              return true;
            }

            state.pendingBrowseId = browseId || '';
            postToNative('navState', { loading: true });

            // 1. Click real mounted guide entry directly (guaranteed 100% native YouTube Music SPA transition!)
            const guideEntries = document.querySelectorAll('ytmusic-guide-entry-renderer, ytmusic-pivot-bar-item-renderer');
            for (const entry of guideEntries) {
              try {
                const data = entry.data || entry.__data?.data;
                const bid = data?.navigationEndpoint?.browseEndpoint?.browseId || '';
                if (bid && bid === browseId) {
                  const target = entry.querySelector('tp-yt-paper-item, a, button') || entry;
                  target.click();
                  setTimeout(() => pushRouteState(browseId), 100);
                  return true;
                }
              } catch (_) {}
            }

            // 2. Dispatch YouTube Music's exact clean browseEndpoint shape via yt-navigate (zero reload!)
            const endpoint = {
              browseEndpoint: {
                browseId: browseId
              }
            };
            const ok = dispatchSpaEndpoint(endpoint);
            if (ok) {
              setTimeout(() => pushRouteState(browseId), 100);
            }
            return ok;
          }

          function spaSearch(query) {
            const q = String(query || '').trim();
            if (!q) return false;
            state.pendingBrowseId = '';
            postToNative('navState', { loading: true });

            const endpoint = {
              searchEndpoint: { query: q }
            };
            if (dispatchSpaEndpoint(endpoint)) {
              return true;
            }

            const box = document.querySelector('ytmusic-search-box');
            const input = box && box.querySelector('input');
            if (input) {
              input.value = q;
              input.dispatchEvent(new Event('input', { bubbles: true }));
              input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
              setTimeout(() => pushRouteState(''), 150);
              return true;
            }
            return false;
          }

          function extractArtwork() {
            const barImg = document.querySelector('ytmusic-player-bar img.image');
            if (barImg && barImg.src && !barImg.src.startsWith('data:')) {
              return barImg.src;
            }
            try {
              const meta = navigator.mediaSession && navigator.mediaSession.metadata;
              if (meta && meta.artwork && meta.artwork.length > 0) {
                const sorted = [...meta.artwork].sort((a, b) => {
                  const sa = parseInt((a.sizes || '0').split('x')[0], 10) || 0;
                  const sb = parseInt((b.sizes || '0').split('x')[0], 10) || 0;
                  return sb - sa;
                });
                if (sorted[0] && sorted[0].src) return sorted[0].src;
              }
            } catch (_) {}
            return '';
          }

          function extractMetadata() {
            let title = '';
            let artist = '';
            let album = '';
            let videoId = '';

            const bar = document.querySelector('ytmusic-player-bar');
            if (bar) {
              const titleEl = bar.querySelector('yt-formatted-string.title, .title');
              if (titleEl) {
                title = (titleEl.textContent || '').trim();
              }
              const subEl = bar.querySelector('.byline-wrapper .subtitle, yt-formatted-string.byline, .byline');
              if (subEl) {
                const raw = (subEl.textContent || '').trim();
                const parts = raw.split(/[•·]/).map(s => s.trim()).filter(Boolean);
                if (parts.length > 0) artist = parts[0];
                if (parts.length > 1) {
                  const second = parts[1];
                  if (!/^\\d{4}$/.test(second)) {
                    album = second;
                  }
                }
              }
            }

            try {
              const meta = navigator.mediaSession && navigator.mediaSession.metadata;
              if (meta) {
                if (!title && meta.title) title = meta.title.trim();
                if (!artist && meta.artist) {
                  artist = meta.artist.split(/[•·]/)[0].trim();
                }
                if (!album && meta.album) album = meta.album.trim();
              }
            } catch (_) {}

            const player = getPlayer();
            try {
              if (player && typeof player.getVideoData === 'function') {
                const vd = player.getVideoData();
                if (vd && vd.video_id) videoId = vd.video_id;
                if (!title && vd && vd.title) title = vd.title;
                if (!artist && vd && vd.author) artist = vd.author;
              }
            } catch (_) {}

            if (!videoId) {
              const urlParams = new URLSearchParams(location.search);
              videoId = urlParams.get('v') || '';
            }

            if (videoId && videoId !== state.lastVideoId) {
              state.lastVideoId = videoId;
              state.lastLyricsText = '';
              // Keep listening history cache fresh whenever a new song starts playing
              browseCache.delete('FEmusic_history|');
              setTimeout(() => prefetchBrowseId('FEmusic_history'), 2500);
            }

            let likeStatus = 'none';
            const likeRenderer = document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer');
            if (likeRenderer) {
              const attr = (likeRenderer.getAttribute('like-status') || '').toUpperCase();
              if (attr === 'LIKE') {
                likeStatus = 'like';
              } else if (attr === 'DISLIKE') {
                likeStatus = 'dislike';
              } else {
                const likeBtn = likeRenderer.querySelector('#button-shape-like button, .like button');
                const dislikeBtn = likeRenderer.querySelector('#button-shape-dislike button, .dislike button');
                if (likeBtn && likeBtn.getAttribute('aria-pressed') === 'true') likeStatus = 'like';
                else if (dislikeBtn && dislikeBtn.getAttribute('aria-pressed') === 'true') likeStatus = 'dislike';
              }
            }

            let repeatMode = 'off';
            if (bar) {
              const rep = (bar.getAttribute('repeat-mode') || bar.getAttribute('repeat-mode_') || '').toUpperCase();
              if (rep === 'ALL') repeatMode = 'all';
              else if (rep === 'ONE') repeatMode = 'one';
              else {
                const repBtn = bar.querySelector('.repeat button, .repeat');
                const aria = ((repBtn && (repBtn.getAttribute('aria-label') || repBtn.getAttribute('title'))) || '').toLowerCase();
                if (aria.includes('repeat one') || aria.includes('单曲循环')) repeatMode = 'one';
                else if (aria.includes('repeat all') || aria.includes('列表循环') || aria.includes('全部循环')) repeatMode = 'all';
              }
            }

            let isShuffled = false;
            if (bar) {
              const shufBtn = bar.querySelector('.shuffle button, .shuffle');
              if (shufBtn) {
                isShuffled = shufBtn.getAttribute('aria-pressed') === 'true'
                  || bar.hasAttribute('shuffle-active')
                  || shufBtn.classList.contains('active');
              }
            }

            const appLayout = document.querySelector('ytmusic-app-layout');
            const isQueueOpen = !!(appLayout && appLayout.hasAttribute('player-page-open'));

            const video = getVideo();
            const isAd = !!(player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting')));

            let currentTime = 0;
            let duration = 0;
            let isPlaying = false;
            let volume = 100;
            let isMuted = false;

            if (video) {
              currentTime = isFinite(video.currentTime) ? video.currentTime : 0;
              duration = isFinite(video.duration) ? video.duration : 0;
              isPlaying = !video.paused && !video.ended && video.readyState > 1;
              volume = Math.round((video.volume || 0) * 100);
              isMuted = !!video.muted;
            }
            if (player && typeof player.getVolume === 'function') {
              try {
                const pv = player.getVolume();
                if (isFinite(pv)) volume = pv;
                if (typeof player.isMuted === 'function') isMuted = !!player.isMuted();
              } catch (_) {}
            }

            return {
              title: title || '',
              artist: artist || '',
              album: album || '',
              artworkURL: extractArtwork(),
              videoId: videoId || '',
              currentTime,
              duration,
              isPlaying,
              likeStatus,
              repeatMode,
              isShuffled,
              volume,
              isMuted,
              isAd,
              isQueueOpen
            };
          }

          function checkAccountState() {
            const signInLink = document.querySelector('ytmusic-nav-bar a.sign-in-link');
            const avatarImg = document.querySelector('ytmusic-nav-bar ytmusic-settings-button img#img, ytmusic-nav-bar yt-img-shadow img#img');
            const avatarURL = (avatarImg && avatarImg.src && !avatarImg.src.startsWith('data:')) ? avatarImg.src : '';
            const isSignedIn = !signInLink && (!!avatarURL || !!document.querySelector('ytmusic-nav-bar ytmusic-settings-button'));
            const name = (avatarImg && avatarImg.alt) ? avatarImg.alt : '';

            const key = `${isSignedIn}|${avatarURL}|${name}`;
            if (key !== state.lastAccountKey) {
              state.lastAccountKey = key;
              postToNative('account', { isSignedIn, avatarURL, name });
            }
          }

          function handleAdSkipping() {
            if (!state.config.skipAds) return;
            const player = getPlayer();
            const video = getVideo();
            const isAd = !!(player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting')));

            if (isAd) {
              if (video && state.wasMutedBeforeAd === null) {
                let playerMuted = video.muted;
                try {
                  if (player && typeof player.isMuted === 'function') playerMuted = !!player.isMuted();
                } catch (_) {}
                state.wasMutedBeforeAd = playerMuted;
              }
              if (video) {
                video.muted = true;
                try {
                  if (player && typeof player.mute === 'function') player.mute();
                } catch (_) {}
                if (isFinite(video.duration) && video.duration > 0 && video.duration < 180) {
                  if (video.currentTime < video.duration - 0.15) {
                    video.currentTime = video.duration - 0.05;
                  }
                }
                video.play().catch(() => {});
              }
              const skipSelectors = [
                '.ytp-skip-ad-button',
                '.ytp-ad-skip-button',
                '.ytp-ad-skip-button-modern',
                'button.ytp-ad-skip-button-modern',
                '.ytp-ad-overlay-close-button'
              ];
              for (const sel of skipSelectors) {
                const btn = document.querySelector(sel);
                if (btn && btn.offsetParent !== null) {
                  btn.click();
                }
              }
            } else if (state.wasMutedBeforeAd !== null) {
              if (video) {
                video.muted = state.wasMutedBeforeAd;
              }
              try {
                if (player) {
                  if (state.wasMutedBeforeAd && typeof player.mute === 'function') player.mute();
                  else if (!state.wasMutedBeforeAd && typeof player.unMute === 'function') player.unMute();
                }
              } catch (_) {}
              state.wasMutedBeforeAd = null;
            }
          }

          function handleStillListeningPopup() {
            if (!state.config.dismissStillListening) return;
            const youThere = document.querySelector('ytmusic-you-there-renderer');
            if (youThere) {
              const dialog = youThere.closest('tp-yt-paper-dialog');
              const isVisible = !dialog || (dialog.style.display !== 'none' && !dialog.hasAttribute('aria-hidden'));
              if (isVisible) {
                const btn = youThere.querySelector('yt-button-renderer button, button, a.yt-simple-endpoint');
                if (btn) {
                  btn.click();
                  const v = getVideo();
                  if (v && v.paused) v.play().catch(() => {});
                }
              }
            }
          }

          function scrapeInPageLyrics() {
            const selectors = [
              'ytmusic-description-shelf-renderer .non-expandable.description',
              'ytmusic-timed-lyrics-renderer',
              '#tab-renderer ytmusic-description-shelf-renderer yt-formatted-string.description'
            ];
            for (const sel of selectors) {
              const el = document.querySelector(sel);
              if (el) {
                const txt = (el.innerText || el.textContent || '').trim();
                if (txt.length > 20 && txt !== state.lastLyricsText) {
                  state.lastLyricsText = txt;
                  postToNative('inPageLyrics', { text: txt });
                  return;
                }
              }
            }
          }

          function tick(force) {
            handleAdSkipping();
            handleStillListeningPopup();
            cleanupOrphanedBackdrops();
            pushRouteState();

            const data = extractMetadata();
            const now = Date.now();
            const metaKey = [
              data.videoId, data.title, data.artist, data.album, data.artworkURL,
              data.isPlaying, data.likeStatus, data.repeatMode, data.isShuffled,
              data.volume, data.isMuted, data.isAd, data.isQueueOpen, Math.round(data.duration)
            ].join('|');

            if (force || metaKey !== state.lastPayloadKey || (data.isPlaying && now - state.lastTimePush >= 220)) {
              state.lastPayloadKey = metaKey;
              state.lastTimePush = now;
              postToNative('state', data);
            }
          }

          window.__YTM_DESKTOP__ = {
            applySettings(cfg) {
              state.config = Object.assign({}, state.config, cfg || {});
              applyStyles();
              cleanupOrphanedBackdrops();
            },
            navigate(path, browseId) {
              return spaNavigateBrowse(path, browseId);
            },
            prefetch(browseId) {
              prefetchBrowseId(browseId);
            },
            search(query) {
              return spaSearch(query);
            },
            goBack() {
              window.history.back();
              setTimeout(() => pushRouteState(''), 150);
            },
            goForward() {
              window.history.forward();
              setTimeout(() => pushRouteState(''), 150);
            },
            playPause() {
              const btn = document.querySelector('ytmusic-player-bar #play-pause-button');
              if (!clickInteractive(btn)) {
                const v = getVideo();
                if (v) { v.paused ? v.play().catch(() => {}) : v.pause(); }
              }
              setTimeout(() => tick(true), 80);
            },
            next() {
              clickInteractive(document.querySelector('ytmusic-player-bar .next-button'));
              setTimeout(() => tick(true), 150);
            },
            previous() {
              clickInteractive(document.querySelector('ytmusic-player-bar .previous-button'));
              setTimeout(() => tick(true), 150);
            },
            seek(seconds) {
              const sec = Math.max(0, Number(seconds) || 0);
              const player = getPlayer();
              if (player && typeof player.seekTo === 'function') {
                player.seekTo(sec, true);
              } else {
                const v = getVideo();
                if (v) v.currentTime = sec;
              }
              setTimeout(() => tick(true), 60);
            },
            setVolume(vol) {
              const clamped = Math.max(0, Math.min(100, Math.round(Number(vol) || 0)));
              const player = getPlayer();
              if (player && typeof player.setVolume === 'function') {
                player.setVolume(clamped);
                if (clamped > 0 && typeof player.unMute === 'function') player.unMute();
              }
              const v = getVideo();
              if (v) {
                v.volume = clamped / 100;
                if (clamped > 0) v.muted = false;
              }
              const slider = document.querySelector('ytmusic-player-bar #volume-slider');
              if (slider && 'value' in slider) {
                slider.value = clamped;
                slider.dispatchEvent(new Event('change', { bubbles: true }));
              }
              setTimeout(() => tick(true), 60);
            },
            toggleMute() {
              const btn = document.querySelector('ytmusic-player-bar .volume');
              if (!clickInteractive(btn)) {
                const v = getVideo();
                if (v) v.muted = !v.muted;
              }
              setTimeout(() => tick(true), 60);
            },
            toggleLike() {
              const btn = document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer #button-shape-like button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer .like button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer .like');
              clickInteractive(btn);
              setTimeout(() => tick(true), 120);
            },
            toggleDislike() {
              const btn = document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer #button-shape-dislike button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer .dislike button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer .dislike');
              clickInteractive(btn);
              setTimeout(() => tick(true), 120);
            },
            toggleShuffle() {
              clickInteractive(document.querySelector('ytmusic-player-bar .shuffle'));
              setTimeout(() => tick(true), 120);
            },
            cycleRepeat() {
              clickInteractive(document.querySelector('ytmusic-player-bar .repeat'));
              setTimeout(() => tick(true), 120);
            },
            toggleQueuePage() {
              const toggleBtn = document.querySelector('ytmusic-player-bar .toggle-player-page-button');
              if (!clickInteractive(toggleBtn)) {
                const app = document.querySelector('ytmusic-app');
                if (app && typeof app.togglePlayerPage === 'function') {
                  app.togglePlayerPage();
                }
              }
              setTimeout(() => tick(true), 120);
            },
            closeQueuePageIfOpen() {
              const appLayout = document.querySelector('ytmusic-app-layout');
              if (appLayout && appLayout.hasAttribute('player-page-open')) {
                clickInteractive(document.querySelector('ytmusic-player-bar .toggle-player-page-button'));
                setTimeout(() => tick(true), 120);
              }
            },
            signIn() {
              const link = document.querySelector('ytmusic-nav-bar a.sign-in-link');
              if (link && link.href) {
                location.href = link.href;
                return;
              }
              location.href = 'https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F';
            },
            focusSearch() {
              const box = document.querySelector('ytmusic-search-box');
              if (box) {
                const input = box.querySelector('input');
                if (input) {
                  box.setAttribute('opened', '');
                  input.focus();
                  input.select();
                } else {
                  box.click();
                }
              }
            }
          };

          function bindVideoEvents() {
            const v = getVideo();
            if (!v || v.__ytmBound) return;
            v.__ytmBound = true;
            ['play', 'pause', 'loadedmetadata', 'durationchange', 'volumechange', 'seeked'].forEach(ev => {
              v.addEventListener(ev, () => tick(true));
            });
          }

          function onSpaNavigateFinish() {
            postToNative('navState', { loading: false });
            state.pendingBrowseId = '';
            pushRouteState('');
            scrapeUserPlaylists();
            requestAnimationFrame(() => window.dispatchEvent(new Event('resize')));
            setTimeout(() => tick(true), 120);
          }

          window.addEventListener('yt-navigate-start', () => {
            postToNative('navState', { loading: true });
          });
          document.addEventListener('yt-navigate-start', () => {
            postToNative('navState', { loading: true });
          });
          window.addEventListener('yt-navigate-finish', onSpaNavigateFinish);
          document.addEventListener('yt-navigate-finish', onSpaNavigateFinish);
          document.addEventListener('yt-page-data-updated', onSpaNavigateFinish);
          window.addEventListener('popstate', () => {
            postToNative('navState', { loading: false });
            state.pendingBrowseId = '';
            pushRouteState('');
          });

          const observer = new MutationObserver(() => {
            bindVideoEvents();
            handleAdSkipping();
            handleStillListeningPopup();
            cleanupOrphanedBackdrops();
          });

          function start() {
            applyStyles();
            bindVideoEvents();
            cleanupOrphanedBackdrops();
            if (document.body) {
              observer.observe(document.body, { childList: true, subtree: true });
            }
            setInterval(() => {
              bindVideoEvents();
              tick(false);
            }, 250);
            setInterval(scrapeInPageLyrics, 2000);
            setInterval(() => {
              checkAccountState();
              scrapeUserPlaylists();
            }, 2500);
            checkAccountState();
            scrapeUserPlaylists();
            pushRouteState();
            tick(true);
            // Warm up primary tabs & thumbnails as soon as ytcfg is ready (retries for slower proxy boots)
            [450, 1500, 3200, 6000].forEach(ms => {
              setTimeout(bootstrapBrowseTemplateFromYtcfg, ms);
            });
          }

          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', start);
          } else {
            start();
          }
        })();
        """
    }
}

import Foundation

enum WebScriptEngine {
    /// Enterprise CSS + anti-popup + default-muted enforcement injected at document start.
    /// Runs in BOTH main frame and embedded iframes (`forMainFrameOnly: false`).
    static func documentStartScript(initialMuted: Bool, initialVolume: Double) -> String {
        let mutedLiteral = initialMuted ? "true" : "false"
        let clampedVol = min(max(initialVolume, 0.0), 1.0)
        return """
        (function() {
            if (window.__cineVaultBooted) return;
            window.__cineVaultBooted = true;

            window.__cvAudioState = {
                muted: \(mutedLiteral),
                volume: \(clampedVol)
            };

            // iOS 12-16 Custom Proxy Scheme (cvhttp/cvhttps) Runtime Compatibility Layer:
            // Polyfills document.cookie + rewrites dynamic fetch/XHR/image/script URLs cleanly without breaking JS syntax.
            var proto = (window.location && window.location.protocol || '').toLowerCase();
            if (proto === 'cvhttps:' || proto === 'cvhttp:') {
                var defaultCustomScheme = proto;
                function mapProxyURL(u) {
                    if (typeof u !== 'string') return u;
                    var t = u.trim();
                    if (t.indexOf('https://') === 0) return 'cvhttps://' + t.slice(8);
                    if (t.indexOf('http://') === 0) return 'cvhttp://' + t.slice(7);
                    if (t.indexOf('//') === 0) return defaultCustomScheme + t;
                    return u;
                }

                // 1. Persistent document.cookie polyfill backed by localStorage
                try {
                    var cookieKey = '__cv_cookies_' + (window.location.hostname || 'default');
                    function readJar() {
                        try { return JSON.parse(localStorage.getItem(cookieKey) || '{}'); } catch(e) { return {}; }
                    }
                    function writeJar(jar) {
                        try { localStorage.setItem(cookieKey, JSON.stringify(jar)); } catch(e) {}
                    }
                    Object.defineProperty(document, 'cookie', {
                        configurable: true,
                        get: function() {
                            var jar = readJar();
                            var out = [];
                            for (var k in jar) {
                                if (Object.prototype.hasOwnProperty.call(jar, k)) {
                                    out.push(k + '=' + jar[k]);
                                }
                            }
                            return out.join('; ');
                        },
                        set: function(val) {
                            if (typeof val !== 'string') return;
                            var first = val.split(';')[0] || '';
                            var eq = first.indexOf('=');
                            if (eq > 0) {
                                var name = first.slice(0, eq).trim();
                                var value = first.slice(eq + 1).trim();
                                var jar = readJar();
                                if (val.toLowerCase().indexOf('max-age=0') !== -1 || val.toLowerCase().indexOf('expires=thu, 01 jan 1970') !== -1) {
                                    delete jar[name];
                                } else {
                                    jar[name] = value;
                                }
                                writeJar(jar);
                            }
                        }
                    });
                } catch(e) {}

                // 2. Hook fetch()
                if (window.fetch) {
                    var origFetch = window.fetch;
                    window.fetch = function(input, init) {
                        try {
                            if (typeof input === 'string') {
                                input = mapProxyURL(input);
                            } else if (input && typeof input.url === 'string') {
                                var mapped = mapProxyURL(input.url);
                                if (mapped !== input.url) {
                                    input = new Request(mapped, input);
                                }
                            }
                        } catch(e) {}
                        return origFetch.call(this, input, init);
                    };
                }

                // 3. Hook XMLHttpRequest.open()
                if (window.XMLHttpRequest && XMLHttpRequest.prototype.open) {
                    var origXHROpen = XMLHttpRequest.prototype.open;
                    XMLHttpRequest.prototype.open = function(method, url) {
                        var args = Array.prototype.slice.call(arguments);
                        if (typeof url === 'string') {
                            args[1] = mapProxyURL(url);
                        }
                        return origXHROpen.apply(this, args);
                    };
                }

                // 4. Hook Element.setAttribute & src/href properties for lazy thumbnails & dynamic scripts
                try {
                    var origSetAttr = Element.prototype.setAttribute;
                    Element.prototype.setAttribute = function(name, value) {
                        if (typeof name === 'string' && typeof value === 'string') {
                            var ln = name.toLowerCase();
                            if (ln === 'src' || ln === 'href' || ln === 'poster' || ln === 'data-src' || ln === 'data-original' || ln === 'action') {
                                value = mapProxyURL(value);
                            }
                        }
                        return origSetAttr.call(this, name, value);
                    };

                    function hookProp(ctor, prop) {
                        if (!ctor || !ctor.prototype) return;
                        var desc = Object.getOwnPropertyDescriptor(ctor.prototype, prop);
                        if (desc && desc.set && desc.get) {
                            Object.defineProperty(ctor.prototype, prop, {
                                configurable: true,
                                enumerable: desc.enumerable,
                                get: function() { return desc.get.call(this); },
                                set: function(v) { return desc.set.call(this, mapProxyURL(v)); }
                            });
                        }
                    }
                    hookProp(HTMLImageElement, 'src');
                    hookProp(HTMLScriptElement, 'src');
                    hookProp(HTMLMediaElement, 'src');
                    hookProp(HTMLSourceElement, 'src');
                    hookProp(HTMLIFrameElement, 'src');
                    hookProp(HTMLLinkElement, 'href');
                } catch(e) {}
            }

            // Prevent intrusive popups/redirects from opening external browser windows
            var origOpen = window.open;
            window.open = function(url) {
                try {
                    if (url && typeof url === 'string' && !url.startsWith('about:')) {
                        window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.cineVaultBridge &&
                        window.webkit.messageHandlers.cineVaultBridge.postMessage({
                            type: 'navigateRequest',
                            url: url
                        });
                    }
                } catch(e) {}
                return null;
            };

            // Keep scrollbars hidden and tap highlight clean without overriding page background/text contrast
            try {
                var style = document.createElement('style');
                style.id = '__cinevault_theme_css';
                style.textContent = `
                    html, body {
                        -webkit-tap-highlight-color: transparent !important;
                    }
                    ::-webkit-scrollbar { display: none !important; }
                `;
                (document.head || document.documentElement).appendChild(style);
            } catch(e) {}

            // Enforce initial mute & volume before first play
            var origPlay = HTMLMediaElement.prototype.play;
            HTMLMediaElement.prototype.play = function() {
                try {
                    if (window.__cvAudioState) {
                        this.muted = !!window.__cvAudioState.muted;
                        this.volume = Number(window.__cvAudioState.volume);
                    }
                } catch(e) {}
                return origPlay.apply(this, arguments);
            };
        })();
        """
    }

    /// Document-end media controller:
    /// - Enforces default mute + custom volume on all `<video>` / `<audio>` tags (including dynamic SPAs)
    /// - Tracks current video playback timestamp and posts snapshots to Swift
    /// - Restores saved video timestamp (`targetSeekTime`) automatically when reopening a movie
    static func documentEndScript(
        initialMuted: Bool,
        initialVolume: Double,
        resumeTime: Double
    ) -> String {
        let mutedLiteral = initialMuted ? "true" : "false"
        let clampedVol = min(max(initialVolume, 0.0), 1.0)
        let seekLiteral = resumeTime >= 2.0 ? String(format: "%.2f", resumeTime) : "0"

        return """
        (function() {
            window.__cvAudioState = window.__cvAudioState || {
                muted: \(mutedLiteral),
                volume: \(clampedVol)
            };

            window.__cvPendingSeek = \(seekLiteral);
            window.__cvSeekApplied = false;

            function postBridge(payload) {
                try {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.cineVaultBridge) {
                        window.webkit.messageHandlers.cineVaultBridge.postMessage(payload);
                    }
                } catch(e) {}
            }

            function applyAudioToMedia(el) {
                if (!el || !window.__cvAudioState) return;
                try {
                    var targetMuted = !!window.__cvAudioState.muted;
                    var targetVol = Number(window.__cvAudioState.volume);
                    if (el.muted !== targetMuted) {
                        el.muted = targetMuted;
                    }
                    if (Math.abs(el.volume - targetVol) > 0.01) {
                        el.volume = targetVol;
                    }
                } catch(e) {}
            }

            function trySeekSavedPosition(video) {
                if (!video || window.__cvSeekApplied || window.__cvPendingSeek < 2) return;
                try {
                    if (video.readyState >= 1 && (!isFinite(video.duration) || video.duration > window.__cvPendingSeek + 1)) {
                        var target = window.__cvPendingSeek;
                        video.currentTime = target;
                        window.__cvSeekApplied = true;
                        postBridge({
                            type: 'seekRestored',
                            currentTime: target
                        });
                    }
                } catch(e) {}
            }

            function pickPrimaryVideo() {
                var videos = Array.prototype.slice.call(document.querySelectorAll('video'));
                if (!videos.length) return null;
                videos.sort(function(a, b) {
                    var scoreA = (a.paused ? 0 : 1000000) + ((a.videoWidth || 0) * (a.videoHeight || 0)) + (a.currentTime || 0);
                    var scoreB = (b.paused ? 0 : 1000000) + ((b.videoWidth || 0) * (b.videoHeight || 0)) + (b.currentTime || 0);
                    return scoreB - scoreA;
                });
                return videos[0];
            }

            function emitProgress(force) {
                var video = pickPrimaryVideo();
                if (!video) return;
                var cur = Number(video.currentTime || 0);
                var dur = Number(video.duration || 0);
                if (!force && cur < 1.5) return;
                postBridge({
                    type: 'playbackProgress',
                    url: window.location.href,
                    title: document.title || '',
                    currentTime: isFinite(cur) ? cur : 0,
                    duration: isFinite(dur) ? dur : 0,
                    videoSrc: video.currentSrc || video.src || '',
                    paused: !!video.paused
                });
            }

            function attachVideoListeners(el) {
                if (el.__cvHooked) return;
                el.__cvHooked = true;
                applyAudioToMedia(el);
                if (el.tagName === 'VIDEO') {
                    trySeekSavedPosition(el);
                }

                el.addEventListener('loadedmetadata', function() {
                    applyAudioToMedia(el);
                    if (el.tagName === 'VIDEO') trySeekSavedPosition(el);
                });
                el.addEventListener('canplay', function() {
                    applyAudioToMedia(el);
                    if (el.tagName === 'VIDEO') trySeekSavedPosition(el);
                });
                el.addEventListener('play', function() {
                    applyAudioToMedia(el);
                    if (el.tagName === 'VIDEO') trySeekSavedPosition(el);
                    emitProgress(true);
                });
                el.addEventListener('pause', function() { emitProgress(true); });
                el.addEventListener('seeked', function() { emitProgress(true); });
            }

            function scanMedia() {
                var nodes = document.querySelectorAll('video, audio');
                for (var i = 0; i < nodes.length; i++) {
                    attachVideoListeners(nodes[i]);
                }
            }

            window.__cineVaultSetAudio = function(muted, volume) {
                window.__cvAudioState = {
                    muted: !!muted,
                    volume: Math.min(Math.max(Number(volume), 0), 1)
                };
                var nodes = document.querySelectorAll('video, audio');
                for (var i = 0; i < nodes.length; i++) {
                    applyAudioToMedia(nodes[i]);
                }
            };

            window.__cineVaultSeekTo = function(seconds) {
                window.__cvPendingSeek = Number(seconds) || 0;
                window.__cvSeekApplied = false;
                var v = pickPrimaryVideo();
                if (v) trySeekSavedPosition(v);
            };

            window.__cineVaultFlushProgress = function() {
                emitProgress(true);
            };

            scanMedia();

            var scanTimer = null;
            var observer = new MutationObserver(function() {
                if (scanTimer) return;
                scanTimer = setTimeout(function() {
                    scanTimer = null;
                    scanMedia();
                }, 450);
            });
            if (document.documentElement) {
                observer.observe(document.documentElement, { childList: true, subtree: true });
            }

            setInterval(function() {
                emitProgress(false);
            }, 2500);

            document.addEventListener('visibilitychange', function() {
                if (document.hidden) emitProgress(true);
            });
            window.addEventListener('pagehide', function() { emitProgress(true); });
            window.addEventListener('beforeunload', function() { emitProgress(true); });
        })();
        """
    }

    static func updateAudioJS(muted: Bool, volume: Double) -> String {
        let mutedLiteral = muted ? "true" : "false"
        let clampedVol = min(max(volume, 0.0), 1.0)
        return "if (window.__cineVaultSetAudio) { window.__cineVaultSetAudio(\(mutedLiteral), \(clampedVol)); }"
    }

    static func seekToJS(seconds: Double) -> String {
        return "if (window.__cineVaultSeekTo) { window.__cineVaultSeekTo(\(String(format: "%.2f", seconds))); }"
    }
}

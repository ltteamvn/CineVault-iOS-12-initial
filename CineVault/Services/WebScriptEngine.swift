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

            // Inject dark enterprise base background immediately to eliminate white web flash
            try {
                var style = document.createElement('style');
                style.id = '__cinevault_theme_css';
                style.textContent = `
                    html, body {
                        background-color: #090B10 !important;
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
                applyAudioToMedia(el);
                if (el.tagName === 'VIDEO') {
                    trySeekSavedPosition(el);
                }
                if (el.__cvHooked) return;
                el.__cvHooked = true;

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

            var observer = new MutationObserver(function() {
                scanMedia();
            });
            if (document.documentElement) {
                observer.observe(document.documentElement, { childList: true, subtree: true });
            }

            setInterval(function() {
                scanMedia();
                emitProgress(false);
            }, 1500);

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

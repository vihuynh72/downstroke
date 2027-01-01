// Adapted from ios-keyboard-dictation, Copyright (c) 2026 Stephan Cilliers, MIT License. Changed: names, one callback for all that
// happens, and it begins by itself as soon as the page is there. The page is almost as it was.
import UIKit
import WebKit

/// The microphone inside a keyboard. iOS gives a keyboard none, but a web page that stands in it may ask for one, and WebKit listens in
/// a process of its own. The page is a dot that nobody sees.
@MainActor
final class WebMicrophone: NSObject {
    enum Event {
        case started
        /// One channel of 16 bits, 16,000 times a second, and how loud it is from 0 to 1.
        case sound(Data, level: Float)
        /// Nil when `stop` has ended it.
        case ended(String?)
    }

    static let rate = 16_000
    private let onEvent: (Event) -> Void
    private let web: WKWebView
    private var isReady = false, isWanted = false, isListening = false
    private var heartbeat: Timer?

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        super.init()
        configuration.userContentController.add(Relay(self), name: "capture")
        web.uiDelegate = self
        web.navigationDelegate = self
        // Hidden, or outside of a window, WebKit would put it to sleep.
        web.alpha = 0.01
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
    }

    func attach(to view: UIView) {
        view.insertSubview(web, at: 0)
        load()
    }

    /// Only a page with a safe address may use the microphone. Nothing is ever fetched from there.
    private func load() { web.loadHTMLString(Self.page, baseURL: URL(string: "https://downstroke.invalid/")) }

    func start() {
        isWanted = true
        guard isReady, !isListening else { return }
        isListening = true
        // When these stop, the page closes the microphone by itself: nobody is listened to behind their back.
        heartbeat = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak web] _ in
            MainActor.assumeIsolated { web?.evaluateJavaScript("captureHeartbeat()") }
        }
        web.evaluateJavaScript("startCapture(); 0") { [weak self] _, error in if let error { self?.end(error.localizedDescription) } }
    }

    func stop() {
        isWanted = false
        guard isListening else { return }
        web.evaluateJavaScript("stopCapture(); 0")
        end(nil)
    }

    private func end(_ why: String?) {
        heartbeat?.invalidate()
        guard isListening else { return }
        (isListening, isWanted) = (false, false)
        onEvent(.ended(why))
    }

    fileprivate func take(_ body: Any) {
        guard let message = body as? [String: Any] else { return }
        switch message["type"] as? String {
        case "ready":
            isReady = true
            if isWanted { start() }
        case "started" where isListening: onEvent(.started)
        case "audio" where isListening:
            guard let sound = (message["data"] as? String).flatMap({ Data(base64Encoded: $0) }) else { return }
            onEvent(.sound(sound, level: (message["rms"] as? NSNumber)?.floatValue ?? 0))
        case "interrupted", "failed": end(message["reason"] as? String ?? "The microphone has stopped")
        default: break
        }
    }

    private static let page = """
    <!doctype html><html><body><script>
    const targetRate = \(rate);
    const post = message => window.webkit.messageHandlers.capture.postMessage(message);
    const encode = samples => {
      const bytes = new Uint8Array(samples.buffer, 0, samples.length * 2);
      let binary = '';
      for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      return btoa(binary);
    };
    let lastHeartbeat = performance.now();
    window.captureHeartbeat = () => { lastHeartbeat = performance.now(); };
    let stopCapture = () => {};
    window.stopCapture = () => stopCapture();
    window.startCapture = async () => {
      let stopping = false, stream, context, source, processor, sink, watchdog;
      const audioSession = navigator.audioSession;
      const previousType = audioSession?.type ?? 'auto';
      const cleanup = () => {
        if (stopping) return;
        stopping = true;
        clearInterval(watchdog);
        if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
        source?.disconnect();
        sink?.disconnect();
        stream?.getTracks().forEach(track => track.stop());
        context?.close().catch(() => {});
        try { if (audioSession) audioSession.type = previousType; } catch (_) {}
      };
      const interrupted = reason => { if (!stopping) { cleanup(); post({ type: 'interrupted', reason }); } };
      stopCapture = cleanup;
      try {
        try { if (audioSession) audioSession.type = 'play-and-record'; } catch (_) {}
        stream = await navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
        });
        if (stopping) { stream.getTracks().forEach(track => track.stop()); return; }
        const track = stream.getAudioTracks()[0];
        track.onended = () => interrupted('track-ended');
        // Defer the AudioContext until capture: creating one can take audio focus.
        context = new AudioContext({ latencyHint: 'interactive' });
        await context.resume();
        processor = context.createScriptProcessor(1024, 1, 1);
        sink = context.createGain();
        sink.gain.value = 0;
        processor.connect(sink);
        sink.connect(context.destination);
        source = context.createMediaStreamSource(stream);
        source.connect(processor);
        context.onstatechange = () => { if (context.state !== 'running') interrupted('context-' + context.state); };
        if (audioSession) audioSession.onstatechange = () => { if (audioSession.state === 'interrupted') interrupted('audio-session-interrupted'); };
        lastHeartbeat = performance.now();
        watchdog = setInterval(() => { if (performance.now() - lastHeartbeat > 3000) interrupted('native-heartbeat-expired'); }, 500);
        const step = context.sampleRate / targetRate;
        let position = 0, sum = 0, count = 0;
        processor.onaudioprocess = event => {
          const input = event.inputBuffer.getChannelData(0);
          const output = new Int16Array(Math.ceil(input.length / step) + 1);
          let written = 0, energy = 0;
          for (const sample of input) {
            energy += sample * sample; sum += sample; count += 1; position += 1;
            if (position >= step) {
              position -= step;
              output[written++] = Math.max(-1, Math.min(1, sum / count)) * 32767;
              sum = 0; count = 0;
            }
          }
          if (written > 0) post({ type: 'audio', data: encode(output.subarray(0, written)), rms: Math.sqrt(energy / input.length) });
        };
        post({ type: 'started', sampleRate: context.sampleRate });
      } catch (error) {
        if (stopping) return;
        cleanup();
        post({ type: 'failed', reason: error.name + ': ' + error.message });
      }
    };
    post({ type: 'ready' });
    </script></body></html>
    """
}

extension WebMicrophone: WKUIDelegate, WKNavigationDelegate {
    /// The permission of the app counts all the same. This only leaves out the question of the page.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        end("The microphone has stopped")
        load()
    }
}

/// WebKit holds on to whoever it tells, and the microphone holds on to WebKit.
private final class Relay: NSObject, WKScriptMessageHandler {
    private weak var microphone: WebMicrophone?
    init(_ microphone: WebMicrophone) { self.microphone = microphone }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { microphone?.take(message.body) }
}

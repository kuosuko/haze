import AVFAudio
import UIKit
import WebKit

/// Records the iPhone microphone from inside the keyboard.
///
/// A keyboard extension can activate an audio session, but its input never
/// starts. WebKit's media process can capture under the containing app's
/// microphone permission, so a tiny hidden web view calls getUserMedia and
/// streams 16 kHz samples back to Swift. Undocumented behaviour: Apple may
/// close it in a later iOS.
@MainActor
final class MicCapture: NSObject {
    enum Failure: Error, LocalizedError {
        /// The containing app has not been granted the microphone.
        case noPermission
        /// The page never reported that capture started.
        case didNotStart(String?)

        var errorDescription: String? {
            switch self {
            case .noPermission: String(localized: "先在 Stick App 允許使用麥克風")
            case .didNotStart(let reason): reason ?? String(localized: "麥克風沒有啟動")
            }
        }
    }

    static let sampleRate = 16_000
    /// Room for the page to open the microphone a second and third time.
    private static let startTimeout: Duration = .seconds(5)

    /// RMS loudness of the last ~21 ms, for the waveform.
    var onLevel: ((Float) -> Void)?
    /// Each ~21 ms of 16 kHz Int16 audio as it arrives, for the draft file.
    var onChunk: ((Data) -> Void)?
    /// Nothing is coming in, and opening the microphone again didn't help.
    var onLost: (() -> Void)?

    /// The page's made-up address; each app has its own.
    private let origin: URL

    init(origin: URL = URL(string: "https://stick.invalid/")!) {
        self.origin = origin
        super.init()
    }

    private(set) var webView: WKWebView?
    private var samples: [Int16] = []
    /// Which recording the page is on; anything from another one is late.
    private var session = 0
    private var isPageLoaded = false
    private var pageLoaded: [CheckedContinuation<Void, Never>] = []
    private var started: CheckedContinuation<Void, Error>?
    private var stopped: CheckedContinuation<Void, Never>?

    static var hasPermission: Bool { AVAudioApplication.shared.recordPermission == .granted }

    /// Builds the web view and loads the page now, so a tap starts at once.
    /// The view goes into `container`; it has to be in a window to run.
    func preload(in container: UIView) {
        guard webView == nil else { return }
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.add(WeakHandler(self), name: "mic")

        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: configuration)
        view.uiDelegate = self
        view.navigationDelegate = self
        view.alpha = 0.02
        view.isUserInteractionEnabled = false
        view.isOpaque = false
        container.addSubview(view)
        // A secure origin: getUserMedia exists only in a secure context.
        view.loadHTMLString(Self.page, baseURL: origin)
        webView = view
    }

    /// The permission check in an extension can lag behind the app's, so the
    /// capture is always tried; a failure without permission says why.
    func start() async throws {
        guard let webView else { throw Failure.didNotStart(nil) }
        if !isPageLoaded { await withCheckedContinuation { pageLoaded.append($0) } }
        // Called off while the page was still loading.
        try Task.checkCancellation()
        samples = []
        session += 1

        let timeout = Task { [weak self] in
            try? await Task.sleep(for: Self.startTimeout)
            self?.finishStart(with: Failure.didNotStart(nil))
        }
        defer { timeout.cancel() }
        do {
            try await withCheckedThrowingContinuation { continuation in
                started = continuation
                webView.evaluateJavaScript("startCapture(\(session))")
            }
        } catch {
            throw Self.hasPermission || error is CancellationError ? error : Failure.noPermission
        }
        keepScreenOn(true)
    }

    /// Stops the microphone and returns what it heard, at 16 kHz.
    func stop() async -> [Int16] {
        keepScreenOn(false)
        // With the page gone nothing answers; what it sent is all here.
        guard let webView, isPageLoaded else { return samples }
        await withCheckedContinuation { continuation in
            stopped = continuation
            webView.evaluateJavaScript("stopCapture()")
        }
        defer { samples = [] }
        return samples
    }

    /// Lets go of the microphone and drops what was recorded.
    func cancel() {
        keepScreenOn(false)
        webView?.evaluateJavaScript("stopCapture()")
        session += 1
        samples = []
        finishStart(with: CancellationError())
    }

    func tearDown() {
        cancel()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
        webView?.removeFromSuperview()
        webView = nil
        isPageLoaded = false
        releasePageWaiters()
    }

    /// Keeps the screen from locking while recording, which would end it.
    /// Two undocumented routes, since a keyboard has no public one:
    /// - the keyboard process's own UIApplication (`UIApplication.shared` is
    ///   unavailable to extensions at compile time, not at run time) is
    ///   asked to disable the idle timer;
    /// - the page plays a silent, unmuted video, which WebKit holds the
    ///   display awake for (`keepAwake()` in the page).
    private func keepScreenOn(_ on: Bool) {
        let selector = NSSelectorFromString("sharedApplication")
        if UIApplication.responds(to: selector),
           let app = UIApplication.perform(selector)?.takeUnretainedValue() as? NSObject {
            app.setValue(on, forKey: "idleTimerDisabled")
        }
        webView?.evaluateJavaScript(on ? "keepAwake()" : "releaseAwake()")
    }

    private func finishStart(with error: Error?) {
        guard let continuation = started else { return }
        started = nil
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
    }

    fileprivate func receive(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        if let id = message["id"] as? Int, id != session { return }
        switch type {
        case "started":
            finishStart(with: nil)
        case "error":
            finishStart(with: Failure.didNotStart(message["message"] as? String))
        case "chunk":
            if let base64 = message["pcm"] as? String, let data = Data(base64Encoded: base64) {
                data.withUnsafeBytes { samples.append(contentsOf: $0.bindMemory(to: Int16.self)) }
                onChunk?(data)
            }
            if let level = message["level"] as? Double { onLevel?(Float(level)) }
        case "lost":
            onLost?()
        case "stopped":
            stopped?.resume()
            stopped = nil
        default:
            break
        }
    }
}

extension MicCapture: WKUIDelegate {
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }
}

extension MicCapture: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isPageLoaded = true
        releasePageWaiters()
    }

    /// A start waiting on the page goes on and times out rather than hang.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        releasePageWaiters()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        releasePageWaiters()
    }

    /// iOS reclaims WebKit's process while the keyboard is in the background.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isPageLoaded = false
        finishStart(with: Failure.didNotStart(nil))
        stopped?.resume()
        stopped = nil
        onLost?()
        webView.loadHTMLString(Self.page, baseURL: origin)
    }

    private func releasePageWaiters() {
        pageLoaded.forEach { $0.resume() }
        pageLoaded = []
    }
}

/// WKUserContentController keeps its handlers strongly; this breaks the cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: MicCapture?

    init(_ target: MicCapture) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        MainActor.assumeIsolated { target?.receive(body) }
    }
}

private extension MicCapture {
    /// Mono, downsampled to 16 kHz Int16 by averaging, posted to Swift as
    /// base64 about every 21 ms with the chunk's loudness.
    static let page = """
    <!doctype html><html><head><meta name="viewport" content="width=device-width"></head><body><script>
    const post = (m) => window.webkit.messageHandlers.mic.postMessage(m);
    const wait = (ms) => new Promise((done) => setTimeout(done, ms));

    // Each recording owns its stream and audio graph, so one that is still
    // closing can never take down the next.
    let current = null;

    function startCapture(id) {
      if (current) end(current);
      const s = current = { id, dead: false, started: false, busy: false, lost: false, repairs: 0, heard: 0, loud: 0 };
      s.watch = setInterval(() => check(s), 250);
      connect(s).catch((error) => {
        if (s.dead) return;
        end(s);
        post({ type: 'error', id, message: String(error && error.message || error) });
      });
    }

    function stopCapture() {
      if (current) end(current);
      current = null;
      post({ type: 'stopped' });
    }

    function end(s) {
      s.dead = true;
      clearInterval(s.watch);
      release(s);
    }

    function release(s) {
      const { stream, context, source, processor } = s;
      s.stream = s.context = s.source = s.processor = null;
      try {
        if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
        if (source) source.disconnect();
        if (stream) stream.getTracks().forEach((t) => t.stop());
        if (context) context.close().catch(() => {});
      } catch (error) {}
    }

    async function connect(s) {
      s.busy = performance.now();
      try {
        const stream = await navigator.mediaDevices.getUserMedia({ audio: {
          channelCount: 1, echoCancellation: false, noiseSuppression: true, autoGainControl: true } });
        s.stream = stream;
        if (s.dead) return release(s);
        const context = s.context = new AudioContext();
        // Now and then this never settles; the check below takes it from there.
        await Promise.race([context.resume(), wait(400)]);
        if (s.dead) return release(s);
        s.source = context.createMediaStreamSource(stream);
        // 1024 frames: a chunk (and a waveform level) about every 21 ms, so the bars move smoothly.
        s.processor = context.createScriptProcessor(1024, 1, 1);
        s.processor.onaudioprocess = reader(s, context.sampleRate / \(sampleRate));
        s.source.connect(s.processor);
        s.processor.connect(context.destination);
        s.heard = s.loud = performance.now();
      } finally {
        s.busy = false;
      }
    }

    // Averages each run of `ratio` input samples into one; the run can span
    // two chunks, so its state carries over.
    function reader(s, ratio) {
      let acc = 0, n = 0, position = 0, next = ratio;
      return (event) => {
        if (s.dead) return;
        const input = event.inputBuffer.getChannelData(0);
        const out = [];
        let sum = 0;
        for (let j = 0; j < input.length; j++) {
          acc += input[j]; n++; position++;
          if (position >= next) {
            const v = Math.max(-1, Math.min(1, acc / n));
            out.push(v * 32767);
            sum += v * v;
            acc = 0; n = 0; next += ratio;
          }
        }
        position -= input.length; next -= input.length;
        s.heard = performance.now();
        if (sum > 0) { s.loud = s.heard; s.lost = false; }
        // Told only now: a microphone that is open but sends nothing hasn't started.
        if (!s.started) { s.started = true; post({ type: 'started', id: s.id }); }
        const pcm = Int16Array.from(out);
        const count = pcm.length;
        const bytes = new Uint8Array(pcm.buffer);
        let binary = '';
        for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
        post({ type: 'chunk', id: s.id, pcm: btoa(binary), level: count ? Math.sqrt(sum / count) : 0 });
      };
    }

    // iOS can suspend the audio, or hand over nothing but zeros, without an
    // error. Then the microphone is opened again; what was heard is kept.
    function check(s) {
      const now = performance.now();
      if (s.dead) return;
      if (s.busy) { if (now - s.busy > 3000) lose(s); return; }
      if (s.context && s.context.state !== 'running') s.context.resume().catch(() => {});
      if (now - s.heard < 900 && now - s.loud < 1500) {
        if (now - s.repaired > 5000) s.repairs = 0;
        return;
      }
      if (s.repairs >= 4) return lose(s);
      s.repairs++;
      s.repaired = now;
      release(s);
      connect(s).catch(() => {});
    }

    function lose(s) {
      if (s.lost) return;
      s.lost = true;
      post({ type: 'lost', id: s.id });
    }

    // A video WebKit keeps the display awake for: it has to have video and
    // unmuted audio and be playing. A 2-pixel canvas and a silent tone.
    let awake = null;
    async function keepAwake() {
      try {
        if (awake) return;
        const canvas = document.createElement('canvas');
        canvas.width = canvas.height = 2;
        const paint = canvas.getContext('2d');
        const video = canvas.captureStream(1).getVideoTracks()[0];
        const ctx = new AudioContext();
        const tone = ctx.createOscillator();
        const silence = ctx.createGain();
        silence.gain.value = 0;
        const sink = ctx.createMediaStreamDestination();
        tone.connect(silence); silence.connect(sink); tone.start();
        const element = document.createElement('video');
        element.playsInline = true;
        element.muted = false;
        element.loop = true;
        element.style.cssText = 'position:fixed;left:0;top:0;width:2px;height:2px';
        element.srcObject = new MediaStream([video, sink.stream.getAudioTracks()[0]]);
        document.body.appendChild(element);
        const timer = setInterval(() => { paint.fillStyle = paint.fillStyle === '#000000' ? '#010101' : '#000000'; paint.fillRect(0, 0, 2, 2); }, 500);
        awake = { element, ctx, tone, timer, video };
        await element.play();
      } catch (error) {}
    }

    function releaseAwake() {
      if (!awake) return;
      try {
        clearInterval(awake.timer);
        awake.element.pause();
        awake.element.srcObject = null;
        awake.element.remove();
        awake.video.stop();
        awake.tone.stop();
        awake.ctx.close();
      } catch (error) {}
      awake = null;
    }
    </script></body></html>
    """
}

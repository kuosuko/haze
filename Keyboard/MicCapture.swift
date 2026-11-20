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
    /// A page that has not started by then is not going to.
    private static let startTimeout: Duration = .seconds(2)

    /// RMS loudness of the last ~21 ms, for the waveform.
    var onLevel: ((Float) -> Void)?

    private(set) var webView: WKWebView?
    private var samples: [Int16] = []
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
        view.loadHTMLString(Self.page, baseURL: URL(string: "https://stick.invalid/"))
        webView = view
    }

    /// The permission check in an extension can lag behind the app's, so the
    /// capture is always tried; a failure without permission says why.
    func start() async throws {
        guard let webView else { throw Failure.didNotStart(nil) }
        if !isPageLoaded { await withCheckedContinuation { pageLoaded.append($0) } }
        samples = []

        let timeout = Task { [weak self] in
            try? await Task.sleep(for: Self.startTimeout)
            self?.finishStart(with: Failure.didNotStart(nil))
        }
        defer { timeout.cancel() }
        do {
            try await withCheckedThrowingContinuation { continuation in
                started = continuation
                webView.evaluateJavaScript("startCapture()")
            }
        } catch {
            throw Self.hasPermission ? error : Failure.noPermission
        }
    }

    /// Stops the microphone and returns what it heard, at 16 kHz.
    func stop() async -> [Int16] {
        guard let webView else { return [] }
        await withCheckedContinuation { continuation in
            stopped = continuation
            webView.evaluateJavaScript("stopCapture()")
        }
        defer { samples = [] }
        return samples
    }

    /// Lets go of the microphone and drops what was recorded.
    func cancel() {
        webView?.evaluateJavaScript("stopCapture()")
        samples = []
    }

    func tearDown() {
        cancel()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
        webView?.removeFromSuperview()
        webView = nil
        isPageLoaded = false
    }

    private func finishStart(with error: Error?) {
        guard let continuation = started else { return }
        started = nil
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
    }

    fileprivate func receive(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "started":
            finishStart(with: nil)
        case "error":
            finishStart(with: Failure.didNotStart(message["message"] as? String))
        case "chunk":
            if let base64 = message["pcm"] as? String, let data = Data(base64Encoded: base64) {
                data.withUnsafeBytes { samples.append(contentsOf: $0.bindMemory(to: Int16.self)) }
            }
            if let level = message["level"] as? Double { onLevel?(Float(level)) }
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
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://stick.invalid/"))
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
    let stream = null, context = null, source = null, processor = null;
    const post = (m) => window.webkit.messageHandlers.mic.postMessage(m);

    async function startCapture() {
      try {
        stream = await navigator.mediaDevices.getUserMedia({ audio: {
          channelCount: 1, echoCancellation: false, noiseSuppression: true, autoGainControl: true } });
        context = new AudioContext();
        await context.resume();
        source = context.createMediaStreamSource(stream);
        // 1024 frames: a chunk (and a waveform level) about every 21 ms, so the bars move smoothly.
        processor = context.createScriptProcessor(1024, 1, 1);
        const ratio = context.sampleRate / \(sampleRate);
        // Averages each run of `ratio` input samples into one; the run can
        // span two chunks, so its state carries over.
        let acc = 0, n = 0, position = 0, next = ratio;
        processor.onaudioprocess = (event) => {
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
          const pcm = Int16Array.from(out);
          const count = pcm.length;
          const bytes = new Uint8Array(pcm.buffer);
          let binary = '';
          for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
          post({ type: 'chunk', pcm: btoa(binary), level: count ? Math.sqrt(sum / count) : 0 });
        };
        source.connect(processor);
        processor.connect(context.destination);
        post({ type: 'started' });
      } catch (error) {
        post({ type: 'error', message: String(error && error.message || error) });
      }
    }

    async function stopCapture() {
      try {
        if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
        if (source) source.disconnect();
        if (stream) stream.getTracks().forEach((t) => t.stop());
        if (context) await context.close();
      } catch (error) {}
      stream = context = source = processor = null;
      post({ type: 'stopped' });
    }
    </script></body></html>
    """
}

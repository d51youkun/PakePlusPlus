
import SwiftUI
import WebKit
import UIKit

final class ConsoleStore: ObservableObject {
    @Published var logs: [String] = []
    // Incoming lines are buffered and flushed to the @Published array at most
    // once every 0.25s, so a chatty page cannot re-render observers per log line.
    private var pending: [String] = []
    private var flushScheduled = false

    func add(_ s: String) {
        DispatchQueue.main.async {
            self.pending.append(s)
            if !self.flushScheduled {
                self.flushScheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    self.flushPending()
                }
            }
        }
    }

    private func flushPending() {
        flushScheduled = false
        guard !pending.isEmpty else { return }
        logs.append(contentsOf: pending)
        pending.removeAll()
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
    }

    func clear() {
        pending.removeAll()
        logs.removeAll()
    }
}

/// WebShell plus its own progress bar. The progress @State lives ONLY in this
/// tiny view, so estimatedProgress KVO updates during a page load re-render
/// just the bar instead of the whole screen (RuntimeView / PreviewView).
struct WebShellWithProgress: View {
    let project: PakeProject
    var overrideURL: URL? = nil
    let console: ConsoleStore
    var onToast: ((String) -> Void)? = nil
    @State private var progress: Double = 0

    var body: some View {
        ZStack(alignment: .top) {
            WebShell(project: project, overrideURL: overrideURL, console: console, onToast: onToast, onProgress: { v in
                // Throttle: ignore sub-0.02 changes, except completion to 1.0.
                if v >= 1.0 {
                    if progress != 1.0 { progress = 1.0 }
                } else if abs(v - progress) >= 0.02 {
                    progress = v
                }
            })
            if project.showProgressBar && progress > 0 && progress < 1 {
                ProgressView(value: progress)
                    .tint(Color(hex: project.themeColor))
            }
        }
    }
}

struct WebShell: UIViewRepresentable {
    let project: PakeProject
    var overrideURL: URL? = nil
    // Plain reference, deliberately NOT @ObservedObject: log publishes must
    // not invalidate this representable. The Coordinator uses it directly.
    var console: ConsoleStore
    var onToast: ((String) -> Void)? = nil
    var onDownloaded: ((URL) -> Void)? = nil
    var onProgress: ((Double) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(project: project, console: console, onToast: onToast, onDownloaded: onDownloaded, onProgress: onProgress)
    }

    static func bridgeScript(debugMode: Bool) -> String {
        // The bridge API is always installed. The console.* wrapping is ONLY
        // installed in debug mode: wrapping every console call on a chatty
        // page floods Swift with messages and was a major source of jank.
        var script = """
        (function(){
          function post(action, payload){
            var msg = {action: action, payload: payload || {}};
            try { window.webkit.messageHandlers.bridge.postMessage(msg); } catch(e){}
          }
          var api = {
            download: function(url){ post('download', {url: String(url)}); },
            openExternal: function(url){ post('openExternal', {url: String(url)}); },
            share: function(text, url){ post('share', {text: String(text||''), url: String(url||'')}); },
            copy: function(text){ post('copy', {text: String(text||'')}); },
            toast: function(m){ post('toast', {message: String(m||'')}); },
            haptic: function(){ post('haptic', {}); },
            getAppInfo: function(){ post('getAppInfo', {}); },
            print: function(){ post('print', {}); }
          };
          window.PakePlus = api;
          window.__PAKEPLUS__ = api;
          window.__TAURI__ = { core: { invoke: function(cmd, args){
            post('tauri', {cmd: String(cmd), args: args || {}});
            return Promise.resolve(null);
          }}};
        """
        if debugMode {
            script += """
              if (window.__pakeConsoleWrapped !== true) {
                window.__pakeConsoleWrapped = true;
                ['log','error','warn','info'].forEach(function(level){
                  var orig = console[level];
                  console[level] = function(){
                    var parts = [];
                    for (var i=0;i<arguments.length;i++){
                      try { parts.push(typeof arguments[i]==='object' ? JSON.stringify(arguments[i]) : String(arguments[i])); }
                      catch(e){ parts.push(String(arguments[i])); }
                    }
                    try { window.webkit.messageHandlers.console.postMessage({level: level, message: parts.join(' ')}); } catch(e){}
                    if (orig) orig.apply(console, arguments);
                  };
                });
              }
            """
        }
        script += "\n})();\n"
        return script
    }

    // MARK: one-tap presets (injected at document start, before user JS)

    static func presetStartScript(_ p: PakeProject) -> String? {
        var parts: [String] = []
        if p.japanPreset { parts.append(Self.japanJS) }
        if p.adBlockPreset { parts.append(Self.adBlockJS) }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: "\n")
    }

    static func presetCSS(_ p: PakeProject) -> String {
        var css: [String] = []
        if p.adBlockPreset { css.append(Self.adBlockCSS) }
        if p.darkModePreset { css.append(Self.darkModeCSS) }
        if p.bigTextPreset { css.append(Self.bigTextCSS) }
        return css.joined(separator: "\n")
    }

    static func presetStyleScript(_ p: PakeProject) -> String? {
        let css = presetCSS(p)
        guard !css.isEmpty else { return nil }
        let escaped = css.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")
        return """
        (function(){
          var css = `\(escaped)`;
          function apply(){
            if (document.getElementById('pake-preset-style')) return;
            var s = document.createElement('style');
            s.id = 'pake-preset-style';
            s.textContent = css;
            (document.head || document.documentElement).appendChild(s);
          }
          apply();
          document.addEventListener('DOMContentLoaded', apply);
        })();
        """
    }

    static let japanJS = """
    (function(){
      try {
        Object.defineProperty(window.navigator, 'language', { get: function(){ return 'ja-JP'; }, configurable: true });
        Object.defineProperty(window.navigator, 'languages', { get: function(){ return Object.freeze(['ja-JP','ja','en-US','en']); }, configurable: true });
      } catch(e){}
      try {
        var OrigDTF = Intl.DateTimeFormat;
        var Wrapped = function(locales, options){
          var o = Object.assign({}, options || {});
          if (!o.timeZone) o.timeZone = 'Asia/Tokyo';
          return new OrigDTF(locales || 'ja-JP', o);
        };
        Wrapped.prototype = OrigDTF.prototype;
        Wrapped.supportedLocalesOf = function(l){ return OrigDTF.supportedLocalesOf(l); };
        Intl.DateTimeFormat = Wrapped;
        Date.prototype.getTimezoneOffset = function(){ return -540; };
      } catch(e){}
      try {
        if (navigator.geolocation) {
          var pos = function(){
            return {
              coords: { latitude: 35.681236, longitude: 139.767125, accuracy: 20, altitude: null, altitudeAccuracy: null, heading: null, speed: null },
              timestamp: Date.now()
            };
          };
          navigator.geolocation.getCurrentPosition = function(success, error, options){ if (success) success(pos()); };
          navigator.geolocation.watchPosition = function(success, error, options){ if (success) success(pos()); return 1; };
          navigator.geolocation.clearWatch = function(id){};
        }
      } catch(e){}
    })();
    """

    static let adBlockJS = """
    (function(){
      var AD_DOMAINS = ['doubleclick.net','googlesyndication.com','googleadservices.com','googleads.','amazon-adsystem.com','ads.yahoo.com','taboola.com','outbrain.com','popads.net','adnxs.com','criteo.com','moatads.com','scorecardresearch.com','adsrvr.org','rubiconproject.com','pubmatic.com','openx.net','casalemedia.com','contextweb.com','smartadserver.com','adform.net','yieldmo.com','sharethrough.com','triplelift.com','indexww.com','sovrn.com','gumgum.com','teads.tv','unrulymedia.com','spotxchange.com','springserve.com','aniview.com','vidoomy.com','adsterra.com','propellerads.com','mgid.com','revcontent.com','content.ad','zergnet.com','adskeeper.com','bidvertiser.com','infolinks.com'];
      function isAdURL(u){
        if (!u) return false;
        for (var i=0;i<AD_DOMAINS.length;i++){ if (u.indexOf(AD_DOMAINS[i]) !== -1) return true; }
        return false;
      }
      try {
        var origOpen = window.open;
        window.open = function(url){
          if (isAdURL(String(url || ''))) return null;
          return origOpen ? origOpen.apply(window, arguments) : null;
        };
      } catch(e){}
      var SELECTORS = 'iframe[src*="doubleclick"],iframe[src*="googlesyndication"],iframe[src*="amazon-adsystem"],iframe[src*="taboola"],iframe[src*="outbrain"],script[src*="googlesyndication"],script[src*="doubleclick"]';
      // Inspect ONE node and its subtree only — never the whole document.
      // (The old version re-scanned the entire DOM on every mutation batch,
      // and its own removals triggered more mutations: a near-endless loop
      // of full-DOM scans on dynamic pages. The CSS preset already hides
      // most ads; this JS is only cleanup for script/iframe elements.)
      function cleanNode(node){
        try {
          if (!node || node.nodeType !== 1) return;
          if (node.matches && node.matches(SELECTORS)) { node.remove(); return; }
          var own = node.src || node.href || '';
          if (own && isAdURL(String(own))) { node.remove(); return; }
          if (!node.querySelectorAll) return;
          var hits = node.querySelectorAll(SELECTORS);
          for (var i=0;i<hits.length;i++){ if (hits[i].remove) hits[i].remove(); }
          var tagged = node.querySelectorAll('iframe,script,ins,a');
          for (var j=0;j<tagged.length;j++){
            var el = tagged[j];
            var u = el.src || el.href || '';
            if (u && isAdURL(String(u)) && el.remove) el.remove();
          }
        } catch(e){}
      }
      function cleanDocument(){ cleanNode(document.documentElement); }
      var pendingNodes = [];
      var flushScheduled = false;
      function flushPending(){
        flushScheduled = false;
        var nodes = pendingNodes;
        pendingNodes = [];
        for (var i=0;i<nodes.length;i++) cleanNode(nodes[i]);
      }
      function start(){
        cleanDocument();
        try {
          var mo = new MutationObserver(function(muts){
            for (var i=0;i<muts.length;i++){
              var added = muts[i].addedNodes;
              for (var j=0;j<added.length;j++) pendingNodes.push(added[j]);
            }
            if (pendingNodes.length && !flushScheduled) {
              flushScheduled = true;
              setTimeout(flushPending, 250);
            }
          });
          mo.observe(document.documentElement, { childList: true, subtree: true });
        } catch(e){}
        // Two delayed one-shot passes for late-injected ads (no interval loop).
        setTimeout(cleanDocument, 1500);
        setTimeout(cleanDocument, 4000);
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
    })();
    """

    static let adBlockCSS = """
    .adsbygoogle, ins.adsbygoogle, [id^="google_ads"], [id^="div-gpt-ad"], .gpt-ad, .dfp-ad,
    .ad-banner, .ads-banner, .advertisement, .ad-container, .ad-wrapper, .ad-slot, .ad-box, .ad-area,
    .banner-ad, .sponsored-ad, #ad-container, .taboola, [id^="taboola"], .outbrain, .OUTBRAIN,
    .mgbox, [class*="adsbygoogle"], iframe[src*="doubleclick.net"], iframe[src*="googlesyndication.com"],
    iframe[src*="amazon-adsystem.com"], iframe[src*="taboola.com"], iframe[src*="outbrain.com"]
    { display: none !important; visibility: hidden !important; height: 0 !important; min-height: 0 !important; }
    """

    static let darkModeCSS = """
    :root { color-scheme: dark !important; }
    html, body { background-color: #121212 !important; color: #eaeaea !important; }
    div, section, article, header, footer, nav, main, aside, table, tr, td, th, ul, ol, li, form, fieldset {
      background-color: #1c1c1e !important; color: #eaeaea !important; border-color: #3a3a3c !important;
    }
    p, span, h1, h2, h3, h4, h5, h6, td, th, li, label, small, strong, em { color: #eaeaea !important; }
    a, a * { color: #8ab4f8 !important; }
    input, textarea, select, button { background-color: #2c2c2e !important; color: #ffffff !important; border-color: #48484a !important; }
    img, video, canvas { filter: brightness(0.92) contrast(1.03); }
    """

    static let bigTextCSS = """
    html { font-size: 20px !important; }
    body { font-size: 1.12rem !important; line-height: 1.75 !important; }
    p, li, td, th, div, span { line-height: 1.75 !important; }
    """

    func makeUIView(context: Context) -> WKWebView {
        let p = project
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "bridge")
        if p.debugMode {
            ucc.add(context.coordinator, name: "console")
        }

        ucc.addUserScript(WKUserScript(source: WebShell.bridgeScript(debugMode: p.debugMode), injectionTime: .atDocumentStart, forMainFrameOnly: false))

        // Presets run at document start, BEFORE jQuery and user JS.
        if let preset = WebShell.presetStartScript(p) {
            ucc.addUserScript(WKUserScript(source: preset, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if let presetStyle = WebShell.presetStyleScript(p) {
            ucc.addUserScript(WKUserScript(source: presetStyle, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }

        if p.injectJQuery, let jqURL = Bundle.main.url(forResource: "jquery.min", withExtension: "js"),
           let jq = try? String(contentsOf: jqURL, encoding: .utf8) {
            ucc.addUserScript(WKUserScript(source: jq, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if !p.customJSAtStart.isEmpty {
            ucc.addUserScript(WKUserScript(source: p.customJSAtStart, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        var cssParts: [String] = []
        if !p.customCSS.isEmpty { cssParts.append(p.customCSS) }
        if !p.elementFilters.isEmpty {
            let sels = p.elementFilters.joined(separator: ", ")
            cssParts.append("\(sels) { display: none !important; }")
        }
        if !p.showScrollIndicators {
            cssParts.append("::-webkit-scrollbar { display: none; }")
        }
        if !cssParts.isEmpty {
            let css = cssParts.joined(separator: "\n")
            let escaped = css.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "$", with: "\\$")
            let js = """
            (function(){ var s = document.createElement('style'); s.textContent = `\(escaped)`; (document.head || document.documentElement).appendChild(s); })();
            """
            ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
        if !p.customJSEnd.isEmpty {
            ucc.addUserScript(WKUserScript(source: p.customJSEnd, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        if #available(iOS 16.4, *) { webView.isInspectable = p.debugMode }
        if !p.customUserAgent.isEmpty { webView.customUserAgent = p.customUserAgent }
        webView.scrollView.bounces = p.scrollBounce
        webView.scrollView.showsVerticalScrollIndicator = p.showScrollIndicators
        webView.scrollView.showsHorizontalScrollIndicator = p.showScrollIndicators
        context.coordinator.webView = webView

        if p.pullToRefresh {
            let rc = UIRefreshControl()
            rc.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
            webView.scrollView.refreshControl = rc
            context.coordinator.refreshControl = rc
        }

        context.coordinator.progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { _, change in
            if let v = change.newValue { onProgress?(v) }
        }

        loadInitial(in: webView)
        return webView
    }

    private func loadInitial(in webView: WKWebView) {
        let p = project
        var target: URL? = overrideURL
        if target == nil, p.restoreLastPage,
           let saved = UserDefaults.standard.string(forKey: "pake_last_url_\(p.id.uuidString)"),
           let u = URL(string: saved) {
            target = u
        }
        if target == nil { target = p.effectiveURL() }
        guard let url = target else { return }
        if url.isFileURL {
            let dir = url.deletingLastPathComponent()
            webView.loadFileURL(url, allowingReadAccessTo: dir)
        } else {
            var req = URLRequest(url: url)
            for (k, v) in p.customHeaders { req.setValue(v, forHTTPHeaderField: k) }
            webView.load(req)
        }
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        let project: PakeProject
        let console: ConsoleStore
        var onToast: ((String) -> Void)?
        var onDownloaded: ((URL) -> Void)?
        var onProgress: ((Double) -> Void)?
        weak var webView: WKWebView?
        weak var refreshControl: UIRefreshControl?
        var progressObservation: NSKeyValueObservation?

        init(project: PakeProject, console: ConsoleStore,
             onToast: ((String) -> Void)?, onDownloaded: ((URL) -> Void)?, onProgress: ((Double) -> Void)?) {
            self.project = project
            self.console = console
            self.onToast = onToast
            self.onDownloaded = onDownloaded
            self.onProgress = onProgress
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
        }

        // MARK: navigation policy
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            if !project.allowJavaScript { preferences.allowsContentJavaScript = false }
            if project.allowDownloads && navigationAction.shouldPerformDownload {
                decisionHandler(.download, preferences)
                return
            }
            if let url = navigationAction.request.url, let host = url.host,
               let mainHost = webView.url?.host, host != mainHost,
               project.allowExternalLinksInBrowser, navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel, preferences)
                return
            }
            decisionHandler(.allow, preferences)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if project.allowDownloads && !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }
        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            let dest = ProjectFiles.downloadsDir().appendingPathComponent(suggestedFilename)
            try? FileManager.default.removeItem(at: dest)
            completionHandler(dest)
        }
        func downloadDidFinish(_ download: WKDownload) {
            onToast?("ダウンロードが完了しました")
        }
        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            onToast?("ダウンロードに失敗しました: \(error.localizedDescription)")
        }

        // MARK: UI delegate
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if project.blockPopups { return nil }
            if let url = navigationAction.request.url {
                if project.allowExternalLinksInBrowser {
                    UIApplication.shared.open(url)
                } else {
                    webView.load(navigationAction.request)
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            refreshControl?.endRefreshing()
            if project.restoreLastPage, let url = webView.url, !url.isFileURL {
                UserDefaults.standard.set(url.absoluteString, forKey: "pake_last_url_\(project.id.uuidString)")
            }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            refreshControl?.endRefreshing()
            console.add("[error] \(error.localizedDescription)")
        }

        // MARK: bridge
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "console" {
                if let body = message.body as? [String: Any] {
                    let level = body["level"] as? String ?? "log"
                    let msg = body["message"] as? String ?? ""
                    console.add("[\(level)] \(msg)")
                }
                return
            }
            guard message.name == "bridge",
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String else { return }
            let payload = body["payload"] as? [String: Any] ?? [:]
            switch action {
            case "download":
                if let s = payload["url"] as? String, let url = URL(string: s) {
                    webView?.load(URLRequest(url: url))
                }
            case "openExternal":
                if let s = payload["url"] as? String, let url = URL(string: s) {
                    UIApplication.shared.open(url)
                }
            case "share":
                let text = payload["text"] as? String ?? ""
                let urlS = payload["url"] as? String ?? ""
                var items: [Any] = []
                if !text.isEmpty { items.append(text) }
                if let u = URL(string: urlS), !urlS.isEmpty { items.append(u) }
                presentShare(items: items)
            case "copy":
                UIPasteboard.general.string = payload["text"] as? String ?? ""
                onToast?("コピーしました")
            case "toast":
                onToast?(payload["message"] as? String ?? "")
            case "haptic":
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            case "getAppInfo":
                let info: [String: Any] = ["name": project.name, "version": project.version, "bundleId": project.bundleId]
                if let data = try? JSONSerialization.data(withJSONObject: info),
                   let json = String(data: data, encoding: .utf8) {
                    webView?.evaluateJavaScript("window.dispatchEvent(new CustomEvent('pake-app-info', {detail: \(json)}))")
                }
            case "print":
                if let wv = webView {
                    let pc = UIPrintInteractionController.shared
                    pc.printFormatter = wv.viewPrintFormatter()
                    pc.present(animated: true)
                }
            case "tauri":
                // Compatibility stub: route Tauri invoke commands to same actions.
                if let cmd = payload["cmd"] as? String { console.add("[tauri] invoke: \(cmd)") }
            default:
                break
            }
        }

        private func presentShare(items: [Any]) {
            guard !items.isEmpty else { return }
            let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
            guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                  let root = scene.keyWindow?.rootViewController else { return }
            var top = root
            while let presented = top.presentedViewController { top = presented }
            if let pop = vc.popoverPresentationController {
                pop.sourceView = top.view
                pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            }
            top.present(vc, animated: true)
        }
    }
}

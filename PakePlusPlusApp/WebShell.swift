
import SwiftUI
import WebKit
import UIKit

final class ConsoleStore: ObservableObject {
    @Published var logs: [String] = []
    func add(_ s: String) {
        DispatchQueue.main.async {
            self.logs.append(s)
            if self.logs.count > 500 { self.logs.removeFirst(self.logs.count - 500) }
        }
    }
    func clear() { logs.removeAll() }
}

struct WebShell: UIViewRepresentable {
    let project: PakeProject
    var overrideURL: URL? = nil
    @ObservedObject var console: ConsoleStore
    var onToast: ((String) -> Void)? = nil
    var onDownloaded: ((URL) -> Void)? = nil
    var onProgress: ((Double) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(project: project, console: console, onToast: onToast, onDownloaded: onDownloaded, onProgress: onProgress)
    }

    static func bridgeScript() -> String {
        return """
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
        })();
        """
    }

    func makeUIView(context: Context) -> WKWebView {
        let p = project
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "bridge")
        ucc.add(context.coordinator, name: "console")

        ucc.addUserScript(WKUserScript(source: WebShell.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: false))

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

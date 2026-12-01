
import SwiftUI
import UIKit

@main
struct PakePlusPlusApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @State private var runtimeProject: PakeProject? = RuntimeLoader.load()
    var body: some View {
        if let p = runtimeProject {
            RuntimeView(project: p)
        } else {
            BuilderRootView()
        }
    }
}

enum RuntimeLoader {
    static func load() -> PakeProject? {
        guard let url = Bundle.main.url(forResource: "pake-config", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let p = try? JSONDecoder().decode(PakeProject.self, from: data) else { return nil }
        return p
    }
    static func runtimeStartURL(project: PakeProject) -> URL? {
        if project.sourceType == .url { return project.effectiveURL() }
        guard let webFiles = Bundle.main.resourceURL?.appendingPathComponent("WebFiles") else { return nil }
        let page = project.startPage.isEmpty ? "index.html" : project.startPage
        let f = webFiles.appendingPathComponent(page)
        if FileManager.default.fileExists(atPath: f.path) { return f }
        let idx = webFiles.appendingPathComponent("index.html")
        if FileManager.default.fileExists(atPath: idx.path) { return idx }
        return nil
    }
}

struct RuntimeView: View {
    let project: PakeProject
    @StateObject private var consoleStore = ConsoleStore()
    @State private var showSplash = true
    @State private var toast: String? = nil
    @State private var showConsole = false
    @State private var progress: Double = 0

    var body: some View {
        ZStack {
            Color(hex: project.backgroundColor).ignoresSafeArea()
            WebShell(project: project, overrideURL: RuntimeLoader.runtimeStartURL(project: project), console: consoleStore, onToast: { msg in
                toast = msg
            }, onProgress: { progress = $0 })
            .ignoresSafeArea(edges: project.safeArea ? [] : .all)

            if project.showProgressBar && progress > 0 && progress < 1 {
                VStack {
                    ProgressView(value: progress).tint(Color(hex: project.themeColor))
                    Spacer()
                }
            }
            if showSplash {
                splashView
                    .transition(.opacity)
            }
            if let toast = toast, !toast.isEmpty {
                VStack {
                    Spacer()
                    Text(toast)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial).clipShape(Capsule())
                        .padding(.bottom, 40)
                }
                .transition(.opacity)
            }
            if project.debugMode {
                VStack {
                    HStack {
                        Spacer()
                        Button("コンソール") { showConsole = true }
                            .padding(8).background(.ultraThinMaterial).clipShape(Capsule()).padding()
                    }
                    Spacer()
                }
            }
        }
        .statusBarHidden(project.immersive)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = project.keepScreenOn
            let delay = max(project.splashSeconds, 0.1)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation { showSplash = false }
            }
            if project.splashSeconds <= 0 { showSplash = false }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: toast) { _, newValue in
            if newValue != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { toast = nil }
            }
        }
        .sheet(isPresented: $showConsole) {
            ConsoleLogView(store: consoleStore)
        }
    }

    private var splashView: some View {
        ZStack {
            Color(hex: project.splashBackgroundColor).ignoresSafeArea()
            VStack(spacing: 16) {
                if let data = splashImageData(), let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: 240, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                } else if let data = project.iconData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                }
                Text(project.name).font(.title2).bold()
                    .foregroundStyle(Color(hex: project.themeColor))
            }
        }
    }

    private func splashImageData() -> Data? {
        if let d = project.splashImageData { return d }
        if let url = Bundle.main.url(forResource: "splash", withExtension: "png") {
            return try? Data(contentsOf: url)
        }
        return nil
    }
}

struct ConsoleLogView: View {
    @ObservedObject var store: ConsoleStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(store.logs.isEmpty ? "（ログはまだありません）" : store.logs.joined(separator: "\n"))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(red: 0.55, green: 1.0, blue: 0.72))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.07))
            .preferredColorScheme(.dark)
            .navigationTitle("コンソールログ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("クリア") { store.clear() } }
            }
        }
    }
}


import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct BuilderRootView: View {
    @StateObject private var store = ProjectStore()
    @State private var showImporter = false
    @State private var importError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                if store.projects.isEmpty {
                    Text("プロジェクトがありません。「＋」から新規作成してください。PakePlusの全機能（VIP機能含む）が制限なく使えます。")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.projects) { p in
                    NavigationLink {
                        ProjectEditorView(store: store, projectID: p.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(p.name).font(.headline)
                                if p.isPrivate { Text("VIP非公開").font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(Color.purple.opacity(0.2)).clipShape(Capsule()) }
                            }
                            Text(p.sourceType == .url ? p.url : p.startPage).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text("\(p.bundleId) ・ v\(p.version)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { store.delete(p) } label: { Label("削除", systemImage: "trash") }
                        Button { store.duplicate(p) } label: { Label("複製", systemImage: "plus.square.on.square") }.tint(.blue)
                    }
                }
            }
            .navigationTitle("PakePlusPlus")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        store.add(PakeProject())
                    } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        showImporter = true
                    } label: { Label("設定JSONを読み込み", systemImage: "square.and.arrow.down") }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let p = PakeProject.importJSON(data) {
                        store.add(p)
                    } else {
                        importError = "JSONの読み込みに失敗しました"
                    }
                }
            }
            .alert("エラー", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK") { importError = nil }
            } message: { Text(importError ?? "") }
        }
    }
}

struct ProjectEditorView: View {
    @ObservedObject var store: ProjectStore
    let projectID: UUID
    @State private var draft: PakeProject
    @State private var iconItem: PhotosPickerItem? = nil
    @State private var splashItem: PhotosPickerItem? = nil
    @State private var showStaticImporter = false
    @State private var headerKey = ""
    @State private var headerValue = ""
    @State private var filtersText = ""

    init(store: ProjectStore, projectID: UUID) {
        self.store = store
        self.projectID = projectID
        let found = store.projects.first(where: { $0.id == projectID }) ?? PakeProject()
        _draft = State(initialValue: found)
        _filtersText = State(initialValue: found.elementFilters.joined(separator: "\n"))
    }

    var body: some View {
        Form {
            Section("基本設定") {
                TextField("アプリ名", text: $draft.name)
                TextField("バンドルID", text: $draft.bundleId).autocorrectionDisabled().textInputAutocapitalization(.never)
                TextField("バージョン (例 1.0.0)", text: $draft.version).textInputAutocapitalization(.never)
                Stepper("バージョンコード: \(draft.versionCode)", value: $draft.versionCode, in: 1...9999)
                TextField("説明", text: $draft.description, axis: .vertical)
                Toggle("非公開プロジェクト (VIP)", isOn: $draft.isPrivate)
                Picker("ソース種別", selection: $draft.sourceType) {
                    ForEach(SourceType.allCases) { t in Text(t.label).tag(t) }
                }
                if draft.sourceType == .url {
                    TextField("URL", text: $draft.url).textInputAutocapitalization(.never).autocorrectionDisabled()
                } else {
                    TextField("開始ページ (既定 index.html)", text: $draft.startPage).textInputAutocapitalization(.never)
                    Button("distフォルダ / HTMLファイルを取り込む") { showStaticImporter = true }
                    Text("取り込み先: Documents/Projects/…/static/").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("アイコン") {
                PhotosPicker(selection: $iconItem, matching: .images) {
                    Label("アイコン画像を選択", systemImage: "photo")
                }
                if let data = draft.iconData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 16))
                }
                Toggle("角丸アイコン", isOn: $draft.iconRoundedCorners)
            }

            Section("スプラッシュ (VIP)") {
                PhotosPicker(selection: $splashItem, matching: .images) {
                    Label("スプラッシュ画像を選択", systemImage: "photo")
                }
                if let data = draft.splashImageData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 120)
                }
                Stepper("表示秒数: \(String(format: "%.1f", draft.splashSeconds))秒", value: $draft.splashSeconds, in: 0...10, step: 0.5)
                TextField("背景色 (HEX)", text: $draft.splashBackgroundColor).textInputAutocapitalization(.never)
            }

            Section("表示・ウィンドウ") {
                Toggle("没入モード (フルスクリーン)", isOn: $draft.immersive)
                Toggle("ナビゲーションバーを表示", isOn: $draft.showNavigationBar)
                Toggle("プログレスバーを表示", isOn: $draft.showProgressBar)
                Picker("ステータスバースタイル", selection: $draft.statusBarStyle) {
                    ForEach(StatusBarStyle.allCases) { s in Text(s.label).tag(s) }
                }
                TextField("テーマカラー (HEX)", text: $draft.themeColor).textInputAutocapitalization(.never)
                TextField("背景色 (HEX)", text: $draft.backgroundColor).textInputAutocapitalization(.never)
                Picker("画面の向き", selection: $draft.orientation) {
                    ForEach(OrientationMode.allCases) { o in Text(o.label).tag(o) }
                }
                Picker("プレビュー端末", selection: $draft.previewDevice) {
                    ForEach(PreviewDevice.allCases) { d in Text(d.label).tag(d) }
                }
                if draft.previewDevice == .custom {
                    Stepper("幅: \(Int(draft.previewWidth))", value: $draft.previewWidth, in: 200...2000, step: 10)
                    Stepper("高さ: \(Int(draft.previewHeight))", value: $draft.previewHeight, in: 200...2000, step: 10)
                }
                Toggle("プルトゥリフレッシュ", isOn: $draft.pullToRefresh)
                Toggle("スクロールバウンス", isOn: $draft.scrollBounce)
                Toggle("スクロールインジケータを表示", isOn: $draft.showScrollIndicators)
                Toggle("セーフエリアを尊重", isOn: $draft.safeArea)
            }

            Section("動作") {
                Picker("ユーザーエージェント (プリセット)", selection: Binding(
                    get: { draft.customUserAgent },
                    set: { draft.customUserAgent = $0 }
                )) {
                    Text("デフォルト").tag("")
                    Text("iPhone Safari").tag(PakeProject.userAgentPresets[1])
                    Text("iPad Safari").tag(PakeProject.userAgentPresets[2])
                    Text("Mac Chrome").tag(PakeProject.userAgentPresets[3])
                    Text("Windows Chrome").tag(PakeProject.userAgentPresets[4])
                }
                TextField("カスタムUA (直接入力可)", text: $draft.customUserAgent, axis: .vertical).textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("画面を常にオン", isOn: $draft.keepScreenOn)
                Toggle("前回のページを復元", isOn: $draft.restoreLastPage)
                Toggle("単一インスタンス (iOSでは標準動作)", isOn: $draft.singleInstance)
                Toggle("外部リンクをブラウザで開く", isOn: $draft.allowExternalLinksInBrowser)
                Toggle("ダウンロードを許可", isOn: $draft.allowDownloads)
                Toggle("ファイルアップロードを許可", isOn: $draft.allowFileUpload)
                Toggle("JavaScriptを許可", isOn: $draft.allowJavaScript)
                Toggle("SSLエラーを無視 (デバッグ)", isOn: $draft.ignoreSSLErrors)
                Toggle("ポップアップをブロック", isOn: $draft.blockPopups)
                VStack(alignment: .leading) {
                    Text("カスタムヘッダー").font(.subheadline)
                    ForEach(draft.customHeaders.sorted(by: { $0.key < $1.key }), id: \.key) { kv in
                        HStack {
                            Text("\(kv.key): \(kv.value)").font(.caption).lineLimit(1)
                            Spacer()
                            Button(role: .destructive) { draft.customHeaders.removeValue(forKey: kv.key) } label: { Image(systemName: "minus.circle") }
                        }
                    }
                    HStack {
                        TextField("キー", text: $headerKey).textInputAutocapitalization(.never)
                        TextField("値", text: $headerValue).textInputAutocapitalization(.never)
                        Button("追加") {
                            if !headerKey.isEmpty { draft.customHeaders[headerKey] = headerValue; headerKey = ""; headerValue = "" }
                        }
                    }
                }
            }

            Section("JS・CSS注入") {
                Text("開始時JS").font(.subheadline)
                TextEditor(text: $draft.customJSAtStart).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("終了時JS").font(.subheadline)
                TextEditor(text: $draft.customJSEnd).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("カスタムCSS").font(.subheadline)
                TextEditor(text: $draft.customCSS).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("非表示にする要素 (CSSセレクタ・1行に1つ)").font(.subheadline)
                TextEditor(text: $filtersText).frame(height: 60).font(.system(size: 12, design: .monospaced))
                    .onChange(of: filtersText) { _, newValue in
                        draft.elementFilters = newValue.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    }
                Toggle("jQueryを注入", isOn: $draft.injectJQuery)
                TextField("注入JSファイル名 (任意)", text: $draft.injectJSFileName).textInputAutocapitalization(.never)
            }

            Section("権限") {
                Toggle("カメラ", isOn: $draft.permCamera)
                Toggle("マイク", isOn: $draft.permMicrophone)
                Toggle("写真ライブラリ", isOn: $draft.permPhotoLibrary)
                Toggle("位置情報", isOn: $draft.permLocation)
                Text("ここでの設定は書き出し設定JSONに記録されます。実際の許可ダイアログはWebページ側の要求時に表示されます。").font(.caption).foregroundStyle(.secondary)
            }

            Section("デバッグ・高度な設定") {
                Toggle("デバッグモード (Webインスペクタ＋コンソール)", isOn: $draft.debugMode)
                Text("高度なJSON設定 (window設定などをJSONで記述。書き出し時にマージされます)").font(.subheadline)
                TextEditor(text: $draft.advancedRawJSON).frame(height: 100).font(.system(size: 12, design: .monospaced))
            }

            Section {
                NavigationLink {
                    PreviewView(project: draft)
                } label: { Label("プレビュー", systemImage: "eye") }
                NavigationLink {
                    ExportView(project: draft)
                } label: { Label("公開 / 出力", systemImage: "square.and.arrow.up") }
            }
        }
        .navigationTitle(draft.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("保存") { store.update(draft) }
            }
        }
        .onDisappear { store.update(draft) }
        .onChange(of: iconItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) { draft.iconData = data }
            }
        }
        .onChange(of: splashItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self) { draft.splashImageData = data }
            }
        }
        .fileImporter(isPresented: $showStaticImporter, allowedContentTypes: [.folder, .html]) { result in
            if case .success(let url) = result { importStatic(from: url) }
        }
    }

    private func importStatic(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let dest = ProjectFiles.staticDir(for: draft.id)
        var isDir: ObjCBool = false
        fm.fileExists(atPath: url.path, isDirectory: &isDir)
        if isDir.boolValue {
            if let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                for item in items {
                    let target = dest.appendingPathComponent(item.lastPathComponent)
                    try? fm.removeItem(at: target)
                    try? fm.copyItem(at: item, to: target)
                }
            }
        } else {
            let target = dest.appendingPathComponent(url.lastPathComponent)
            try? fm.removeItem(at: target)
            try? fm.copyItem(at: url, to: target)
            draft.startPage = url.lastPathComponent
            if draft.sourceType == .url { draft.sourceType = .singleHTML }
        }
    }
}

struct PreviewView: View {
    let project: PakeProject
    @StateObject private var consoleStore = ConsoleStore()
    @State private var showConsole = false
    @State private var toast: String? = nil
    @State private var progress: Double = 0

    private var frameSize: CGSize {
        switch project.previewDevice {
        case .iPhone: return CGSize(width: 390, height: 844)
        case .iPad: return CGSize(width: 820, height: 1180)
        case .desktop: return CGSize(width: 1280, height: 800)
        case .custom: return CGSize(width: project.previewWidth, height: project.previewHeight)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if project.showProgressBar && progress > 0 && progress < 1 {
                ProgressView(value: progress).tint(Color(hex: project.themeColor))
            }
            ScrollView([.horizontal, .vertical]) {
                WebShell(project: project, console: consoleStore, onToast: { toast = $0 }, onProgress: { progress = $0 })
                    .frame(width: frameSize.width, height: frameSize.height)
                    .border(Color.secondary.opacity(0.4))
                    .padding()
            }
            if let toast = toast, !toast.isEmpty {
                Text(toast).font(.caption).padding(8)
            }
        }
        .navigationTitle("プレビュー")
        .toolbar {
            if project.debugMode {
                ToolbarItem(placement: .primaryAction) {
                    Button("コンソール") { showConsole = true }
                }
            }
        }
        .sheet(isPresented: $showConsole) { ConsoleLogView(store: consoleStore) }
    }
}

struct ExportView: View {
    let project: PakeProject
    @State private var ipaURL: URL? = nil
    @State private var jsonURL: URL? = nil
    @State private var exporting = false
    @State private var errorText: String? = nil

    var body: some View {
        Form {
            Section("IPAを出力") {
                Text("現在のプロジェクト設定を埋め込んだ未署名IPAを生成します。インストールには署名ツール（AltStore / SideStore / LiveContainer等）で再署名してください。")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    exporting = true
                    DispatchQueue.global(qos: .userInitiated).async {
                        do {
                            let url = try IPAExporter.exportIPA(project: project)
                            DispatchQueue.main.async { ipaURL = url; exporting = false }
                        } catch {
                            DispatchQueue.main.async { errorText = error.localizedDescription; exporting = false }
                        }
                    }
                } label: {
                    HStack { Image(systemName: "shippingbox"); Text("IPAを出力") }
                }
                .disabled(exporting)
                if exporting { ProgressView("生成中…") }
                if let ipaURL = ipaURL {
                    ShareLink(item: ipaURL) { Label("IPAを共有 / 保存", systemImage: "square.and.arrow.up") }
                    Text(ipaURL.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("設定JSON") {
                Button("設定JSONを書き出し") {
                    if let data = project.exportJSONData() {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(project.name)-config.json")
                        try? data.write(to: url)
                        jsonURL = url
                    }
                }
                if let jsonURL = jsonURL {
                    ShareLink(item: jsonURL) { Label("設定JSONを共有 / 保存", systemImage: "square.and.arrow.up") }
                }
                Text("読み込みはプロジェクト一覧の「設定JSONを読み込み」から行えます（PakePlus形式の設定と互換）。").font(.caption).foregroundStyle(.secondary)
            }
            Section("クラウドビルド案内") {
                Text("同じ設定JSONを使って、GitHub Actionsでクラウドビルドもできます。リポジトリに設定を置いて「Build IPA」ワークフローを実行すると、未署名IPAがReleasesに公開され、直接ダウンロードできます。")
                    .font(.caption).foregroundStyle(.secondary)
                Link("GitHub Actions を開く", destination: URL(string: "https://github.com/d51youkun/PakePlusPlus/actions")!)
                Link("最新IPAをダウンロード", destination: URL(string: "https://github.com/d51youkun/PakePlusPlus/releases")!)
            }
        }
        .navigationTitle("公開 / 出力")
        .alert("エラー", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
    }
}

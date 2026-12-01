
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Theme (strong, clearly distinguishable colors)

enum AppTheme {
    static let primary = Color(red: 0.42, green: 0.30, blue: 0.95) // strong purple #6C4CF1
    static let basic = Color.blue
    static let icon = Color.orange
    static let splash = Color.purple
    static let display = Color.teal
    static let behavior = Color.green
    static let injection = Color.pink
    static let permission = Color.indigo
    static let debug = Color(red: 0.23, green: 0.23, blue: 0.26) // dark gray

    static func sourceColor(_ t: SourceType) -> Color {
        switch t {
        case .url: return .blue
        case .singleHTML: return .orange
        case .distFolder: return .green
        }
    }
    static func sourceBadgeLabel(_ t: SourceType) -> String {
        switch t {
        case .url: return "URL"
        case .singleHTML: return "単一HTML"
        case .distFolder: return "distフォルダ"
        }
    }
    static func sourceIcon(_ t: SourceType) -> String {
        switch t {
        case .url: return "link"
        case .singleHTML: return "doc.text.fill"
        case .distFolder: return "folder.fill"
        }
    }
}

/// Section header: filled color chip with a white SF Symbol + bold dark title.
struct SectionHeader: View {
    let icon: String
    let color: Color
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
        }
        .textCase(nil)
    }
}

/// Filled badge with white text.
struct FilledBadge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2).bold()
            .foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color)
            .clipShape(Capsule())
    }
}

/// One-tap preset row: colored icon chip + bold title + description + toggle.
struct PresetRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).bold().foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(color)
        }
    }
}

/// Big source-type selection card (selected = filled color + white text).
struct SourceCard: View {
    let type: SourceType
    let selected: Bool
    let action: () -> Void
    private var color: Color { AppTheme.sourceColor(type) }
    private var subtitle: String {
        switch type {
        case .url: return "WebサイトのURL"
        case .singleHTML: return "HTMLをそのままアプリ化"
        case .distFolder: return "Web一式をアプリ化"
        }
    }
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: AppTheme.sourceIcon(type))
                    .font(.system(size: 20, weight: .bold))
                Text(AppTheme.sourceBadgeLabel(type))
                    .font(.subheadline).bold()
                Text(subtitle)
                    .font(.caption2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(selected ? .white : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12).padding(.horizontal, 4)
            .background(selected ? color : Color(.secondarySystemGroupedBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(color, lineWidth: selected ? 0 : 2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct BuilderRootView: View {
    @StateObject private var store = ProjectStore()
    @State private var showImporter = false
    @State private var importError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                if store.projects.isEmpty {
                    Text("プロジェクトがありません。「＋」から新規作成してください。PakePlusの全機能（VIP機能含む）が制限なく使えます。")
                        .foregroundStyle(.primary)
                }
                ForEach(store.projects) { p in
                    NavigationLink {
                        ProjectEditorView(store: store, projectID: p.id)
                    } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(AppTheme.sourceColor(p.sourceType))
                                .frame(width: 6)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(p.name).font(.headline).foregroundStyle(.primary)
                                    if p.isPrivate { FilledBadge(text: "非公開", color: .purple) }
                                }
                                HStack(spacing: 6) {
                                    FilledBadge(text: AppTheme.sourceBadgeLabel(p.sourceType), color: AppTheme.sourceColor(p.sourceType))
                                    Text(p.sourceType == .url ? p.url : p.startPage)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Text("\(p.bundleId) ・ v\(p.version)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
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
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("何をアプリにしますか？")
                        .font(.subheadline).bold().foregroundStyle(.primary)
                    HStack(spacing: 8) {
                        SourceCard(type: .url, selected: draft.sourceType == .url) { draft.sourceType = .url }
                        SourceCard(type: .singleHTML, selected: draft.sourceType == .singleHTML) { draft.sourceType = .singleHTML }
                        SourceCard(type: .distFolder, selected: draft.sourceType == .distFolder) { draft.sourceType = .distFolder }
                    }
                    Text(sourceHint)
                        .font(.caption).foregroundStyle(.secondary)
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                TextField("アプリ名", text: $draft.name)
                TextField("バンドルID", text: $draft.bundleId).autocorrectionDisabled().textInputAutocapitalization(.never)
                TextField("バージョン (例 1.0.0)", text: $draft.version).textInputAutocapitalization(.never)
                Stepper("バージョンコード: \(draft.versionCode)", value: $draft.versionCode, in: 1...9999)
                TextField("説明", text: $draft.description, axis: .vertical)
                Toggle("非公開プロジェクト (VIP)", isOn: $draft.isPrivate).tint(.purple)
                if draft.sourceType == .url {
                    TextField("URL", text: $draft.url).textInputAutocapitalization(.never).autocorrectionDisabled()
                } else {
                    TextField("開始ページ (既定 index.html)", text: $draft.startPage).textInputAutocapitalization(.never)
                    Button {
                        showStaticImporter = true
                    } label: {
                        Label(draft.sourceType == .singleHTML ? "HTMLファイルを取り込む" : "distフォルダを取り込む", systemImage: "square.and.arrow.down")
                            .bold()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.sourceColor(draft.sourceType))
                    Text("取り込んだファイルはアプリの中にそのまま入ります。出力画面でIPAにすると、このHTMLがそのまま入ったIPAが作られます。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                SectionHeader(icon: "gearshape.fill", color: AppTheme.basic, title: "基本設定")
            }

            Section {
                PhotosPicker(selection: $iconItem, matching: .images) {
                    Label("アイコン画像を選択", systemImage: "photo")
                        .bold().foregroundStyle(AppTheme.icon)
                }
                if let data = draft.iconData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 16))
                }
                Toggle("角丸アイコン", isOn: $draft.iconRoundedCorners).tint(AppTheme.icon)
            } header: {
                SectionHeader(icon: "app.fill", color: AppTheme.icon, title: "アイコン")
            }

            Section {
                PhotosPicker(selection: $splashItem, matching: .images) {
                    Label("スプラッシュ画像を選択", systemImage: "photo")
                        .bold().foregroundStyle(AppTheme.splash)
                }
                if let data = draft.splashImageData, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 120)
                }
                Stepper("表示秒数: \(String(format: "%.1f", draft.splashSeconds))秒", value: $draft.splashSeconds, in: 0...10, step: 0.5)
                TextField("背景色 (HEX)", text: $draft.splashBackgroundColor).textInputAutocapitalization(.never)
            } header: {
                SectionHeader(icon: "photo.fill", color: AppTheme.splash, title: "スプラッシュ (VIP)")
            }

            Section {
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
            } header: {
                SectionHeader(icon: "display", color: AppTheme.display, title: "表示・ウィンドウ")
            }

            Section {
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
                    Text("カスタムヘッダー").font(.subheadline).bold()
                    ForEach(draft.customHeaders.sorted(by: { $0.key < $1.key }), id: \.key) { kv in
                        HStack {
                            Text("\(kv.key): \(kv.value)").font(.caption).lineLimit(1)
                            Spacer()
                            Button(role: .destructive) { draft.customHeaders.removeValue(forKey: kv.key) } label: { Image(systemName: "minus.circle.fill") }
                        }
                    }
                    HStack {
                        TextField("キー", text: $headerKey).textInputAutocapitalization(.never)
                        TextField("値", text: $headerValue).textInputAutocapitalization(.never)
                        Button("追加") {
                            if !headerKey.isEmpty { draft.customHeaders[headerKey] = headerValue; headerKey = ""; headerValue = "" }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                    }
                }
            } header: {
                SectionHeader(icon: "bolt.fill", color: AppTheme.behavior, title: "動作")
            }

            Section {
                Text("プリセット（ワンタップで有効化）")
                    .font(.subheadline).bold().foregroundStyle(.primary)
                PresetRow(icon: "eye.slash.fill", color: .red, title: "広告ブロック",
                          detail: "広告バナー・広告iframe・ポップアップ広告を非表示にします",
                          isOn: $draft.adBlockPreset)
                PresetRow(icon: "location.fill", color: .pink, title: "日本からアクセス偽装",
                          detail: "言語を日本語、タイムゾーンを東京、位置情報を東京駅付近に見せます",
                          isOn: $draft.japanPreset)
                PresetRow(icon: "moon.fill", color: .indigo, title: "ダークモード強制",
                          detail: "ページ全体を暗い背景・明るい文字に変えます",
                          isOn: $draft.darkModePreset)
                PresetRow(icon: "textformat.size", color: .teal, title: "文字を大きく",
                          detail: "ページの文字サイズを大きくして読みやすくします",
                          isOn: $draft.bigTextPreset)
                Text("プリセットは、あなたのJSより前に読み込み時に自動で適用されます。")
                    .font(.caption).foregroundStyle(.secondary)

                Text("開始時JS").font(.subheadline).bold()
                TextEditor(text: $draft.customJSAtStart).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("終了時JS").font(.subheadline).bold()
                TextEditor(text: $draft.customJSEnd).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("カスタムCSS").font(.subheadline).bold()
                TextEditor(text: $draft.customCSS).frame(height: 80).font(.system(size: 12, design: .monospaced))
                Text("非表示にする要素 (CSSセレクタ・1行に1つ)").font(.subheadline).bold()
                TextEditor(text: $filtersText).frame(height: 60).font(.system(size: 12, design: .monospaced))
                    .onChange(of: filtersText) { _, newValue in
                        draft.elementFilters = newValue.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    }
                Toggle("jQueryを注入", isOn: $draft.injectJQuery)
                TextField("注入JSファイル名 (任意)", text: $draft.injectJSFileName).textInputAutocapitalization(.never)
            } header: {
                SectionHeader(icon: "curlybraces", color: AppTheme.injection, title: "JS・CSS注入")
            }

            Section {
                Toggle("カメラ", isOn: $draft.permCamera)
                Toggle("マイク", isOn: $draft.permMicrophone)
                Toggle("写真ライブラリ", isOn: $draft.permPhotoLibrary)
                Toggle("位置情報", isOn: $draft.permLocation)
                Text("ここでの設定は書き出し設定JSONに記録されます。実際の許可ダイアログはWebページ側の要求時に表示されます。").font(.caption).foregroundStyle(.secondary)
            } header: {
                SectionHeader(icon: "lock.shield.fill", color: AppTheme.permission, title: "権限")
            }

            Section {
                Toggle("デバッグモード (Webインスペクタ＋コンソール)", isOn: $draft.debugMode)
                Text("高度なJSON設定 (window設定などをJSONで記述。書き出し時にマージされます)").font(.subheadline).bold()
                TextEditor(text: $draft.advancedRawJSON).frame(height: 100).font(.system(size: 12, design: .monospaced))
            } header: {
                SectionHeader(icon: "wrench.and.screwdriver.fill", color: AppTheme.debug, title: "デバッグ・高度な設定")
            }

            Section {
                NavigationLink {
                    PreviewView(project: draft)
                } label: {
                    HStack {
                        Image(systemName: "eye.fill")
                        Text("プレビュー").bold()
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .listRowBackground(AppTheme.primary)
                NavigationLink {
                    ExportView(project: draft)
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up.fill")
                        Text("公開 / 出力").bold()
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.blue)
            } header: {
                SectionHeader(icon: "paperplane.fill", color: AppTheme.primary, title: "プレビュー / 出力")
            }
        }
        .navigationTitle(draft.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("保存") { store.update(draft) }
                    .bold()
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.primary)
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

    private var sourceHint: String {
        switch draft.sourceType {
        case .url: return "入力したURLを開くアプリを作ります。"
        case .singleHTML: return "HTMLファイルを取り込むと、そのHTMLがそのまま入ったアプリ（IPA）が作られます。ネットなしでも表示できます。"
        case .distFolder: return "Vue/Reactなどのdistフォルダ一式を取り込むと、index.htmlから始まるアプリ（IPA）が作られます。"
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
            if draft.sourceType == .url { draft.sourceType = .distFolder }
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
    @State private var device: PreviewDevice

    init(project: PakeProject) {
        self.project = project
        _device = State(initialValue: project.previewDevice)
    }

    private var frameSize: CGSize {
        switch device {
        case .iPhone: return CGSize(width: 390, height: 844)
        case .iPad: return CGSize(width: 820, height: 1180)
        case .desktop: return CGSize(width: 1280, height: 800)
        case .custom: return CGSize(width: project.previewWidth, height: project.previewHeight)
        }
    }

    private func shortLabel(_ d: PreviewDevice) -> String {
        switch d {
        case .iPhone: return "iPhone"
        case .iPad: return "iPad"
        case .desktop: return "PC"
        case .custom: return "カスタム"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Device-mode selector: selected = filled primary + white text.
            HStack(spacing: 6) {
                ForEach(PreviewDevice.allCases) { d in
                    Button {
                        device = d
                    } label: {
                        Text(shortLabel(d))
                            .font(.subheadline).bold()
                            .foregroundStyle(device == d ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(device == d ? AppTheme.primary : Color(.secondarySystemBackground))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(AppTheme.primary, lineWidth: device == d ? 0 : 1.5)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))

            if project.showProgressBar && progress > 0 && progress < 1 {
                ProgressView(value: progress).tint(Color(hex: project.themeColor))
            }
            ScrollView([.horizontal, .vertical]) {
                WebShell(project: project, console: consoleStore, onToast: { toast = $0 }, onProgress: { progress = $0 })
                    .frame(width: frameSize.width, height: frameSize.height)
                    .border(AppTheme.primary, width: 2)
                    .padding()
            }
            if let toast = toast, !toast.isEmpty {
                Text(toast)
                    .font(.subheadline).bold()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.black.opacity(0.85))
                    .clipShape(Capsule())
                    .padding(.bottom, 8)
            }
        }
        .navigationTitle("プレビュー")
        .toolbar {
            if project.debugMode {
                ToolbarItem(placement: .primaryAction) {
                    Button("コンソール") { showConsole = true }
                        .bold()
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.debug)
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

    private var ipaExplanation: String {
        switch project.sourceType {
        case .url:
            return "入力したURL（\(project.url)）を開くアプリとしてIPAが作られます。"
        case .singleHTML:
            return "取り込んだHTMLファイル（\(project.startPage)）がそのままアプリの中に入ったIPAが作られます。起動すると、そのHTMLがそのまま表示されます。"
        case .distFolder:
            return "取り込んだdistフォルダ一式がそのままアプリの中に入ったIPAが作られます。起動すると \(project.startPage) から表示されます。"
        }
    }

    var body: some View {
        Form {
            Section {
                Text(ipaExplanation)
                    .font(.subheadline).bold().foregroundStyle(.primary)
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
                    HStack { Image(systemName: "shippingbox.fill"); Text("IPAを出力").bold() }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.primary)
                .controlSize(.large)
                .disabled(exporting)
                if exporting { ProgressView("生成中…") }
                if let ipaURL = ipaURL {
                    ShareLink(item: ipaURL) { Label("IPAを共有 / 保存", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                    Text(ipaURL.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                SectionHeader(icon: "shippingbox.fill", color: AppTheme.primary, title: "IPAを出力")
            }
            Section {
                Button("設定JSONを書き出し") {
                    if let data = project.exportJSONData() {
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(project.name)-config.json")
                        try? data.write(to: url)
                        jsonURL = url
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                if let jsonURL = jsonURL {
                    ShareLink(item: jsonURL) { Label("設定JSONを共有 / 保存", systemImage: "square.and.arrow.up") }
                }
                Text("読み込みはプロジェクト一覧の「設定JSONを読み込み」から行えます（PakePlus形式の設定と互換）。").font(.caption).foregroundStyle(.secondary)
            } header: {
                SectionHeader(icon: "doc.text.fill", color: .blue, title: "設定JSON")
            }
            Section {
                Text("同じ設定JSONを使って、GitHub Actionsでクラウドビルドもできます。リポジトリに設定を置いて「Build IPA」ワークフローを実行すると、未署名IPAがReleasesに公開され、直接ダウンロードできます。")
                    .font(.caption).foregroundStyle(.secondary)
                Link("GitHub Actions を開く", destination: URL(string: "https://github.com/d51youkun/PakePlusPlus/actions")!)
                    .bold().foregroundStyle(.teal)
                Link("最新IPAをダウンロード", destination: URL(string: "https://github.com/d51youkun/PakePlusPlus/releases")!)
                    .bold().foregroundStyle(.teal)
            } header: {
                SectionHeader(icon: "cloud.fill", color: .teal, title: "クラウドビルド案内")
            }
        }
        .navigationTitle("公開 / 出力")
        .alert("エラー", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
    }
}


import Foundation
import SwiftUI

enum SourceType: String, Codable, CaseIterable, Identifiable {
    case url, singleHTML, distFolder
    var id: String { rawValue }
    var label: String {
        switch self {
        case .url: return "URL"
        case .singleHTML: return "単一HTMLファイル"
        case .distFolder: return "distフォルダ"
        }
    }
}

enum StatusBarStyle: String, Codable, CaseIterable, Identifiable {
    case dark, light
    var id: String { rawValue }
    var label: String { self == .dark ? "ダーク" : "ライト" }
}

enum OrientationMode: String, Codable, CaseIterable, Identifiable {
    case any, portrait, landscape
    var id: String { rawValue }
    var label: String {
        switch self { case .any: return "自由"; case .portrait: return "縦のみ"; case .landscape: return "横のみ" }
    }
}

enum PreviewDevice: String, Codable, CaseIterable, Identifiable {
    case iPhone, iPad, desktop, custom
    var id: String { rawValue }
    var label: String {
        switch self { case .iPhone: return "iPhone"; case .iPad: return "iPad"; case .desktop: return "デスクトップ"; case .custom: return "カスタム" }
    }
}

struct PakeProject: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "My App"
    var bundleId: String = "com.example.myapp"
    var version: String = "1.0.0"
    var versionCode: Int = 1
    var description: String = ""
    var isPrivate: Bool = false // VIP: private project

    var sourceType: SourceType = .url
    var url: String = "https://example.com"
    var startPage: String = "index.html"

    var iconData: Data? = nil
    var iconRoundedCorners: Bool = true

    // VIP splash
    var splashImageData: Data? = nil
    var splashSeconds: Double = 2.0
    var splashBackgroundColor: String = "#6C4CF1"

    // display
    var immersive: Bool = false
    var showNavigationBar: Bool = true
    var showProgressBar: Bool = true
    var statusBarStyle: StatusBarStyle = .dark
    var themeColor: String = "#6C4CF1"
    var backgroundColor: String = "#FFFFFF"
    var orientation: OrientationMode = .any
    var previewDevice: PreviewDevice = .iPhone
    var previewWidth: Double = 390
    var previewHeight: Double = 844
    var pullToRefresh: Bool = false
    var scrollBounce: Bool = true
    var showScrollIndicators: Bool = true
    var safeArea: Bool = true

    // behavior
    var customUserAgent: String = ""
    var keepScreenOn: Bool = false
    var restoreLastPage: Bool = false
    var singleInstance: Bool = true
    var allowExternalLinksInBrowser: Bool = false
    var allowDownloads: Bool = true
    var allowFileUpload: Bool = true
    var allowJavaScript: Bool = true
    var ignoreSSLErrors: Bool = false
    var customHeaders: [String: String] = [:]
    var blockPopups: Bool = false

    // injection
    var customJSAtStart: String = ""
    var customJSEnd: String = ""
    var customCSS: String = ""
    var elementFilters: [String] = []
    var injectJQuery: Bool = false
    var injectJSFileName: String = ""

    // one-tap JS presets (injected at document start, before user JS)
    var adBlockPreset: Bool = false
    var japanPreset: Bool = false
    var darkModePreset: Bool = false
    var bigTextPreset: Bool = false

    // permissions
    var permCamera: Bool = false
    var permMicrophone: Bool = false
    var permPhotoLibrary: Bool = false
    var permLocation: Bool = false

    var debugMode: Bool = false
    var advancedRawJSON: String = ""

    static let userAgentPresets: [String] = [
        "",
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36",
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"
    ]

    func effectiveURL() -> URL? {
        switch sourceType {
        case .url:
            var s = url.trimmingCharacters(in: .whitespaces)
            if !s.isEmpty && !s.contains("://") { s = "https://" + s }
            return URL(string: s)
        case .singleHTML, .distFolder:
            let dir = ProjectFiles.staticDir(for: id)
            let page = startPage.isEmpty ? "index.html" : startPage
            let f = dir.appendingPathComponent(page)
            if FileManager.default.fileExists(atPath: f.path) { return f }
            let idx = dir.appendingPathComponent("index.html")
            if FileManager.default.fileExists(atPath: idx.path) { return idx }
            return nil
        }
    }

    // Merge advancedRawJSON leniently into exported dictionary representation.
    func exportDictionary() -> [String: Any] {
        let enc = JSONEncoder()
        var dict: [String: Any] = [:]
        if let data = try? enc.encode(self),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dict = obj
        }
        dict.removeValue(forKey: "iconData")
        dict.removeValue(forKey: "splashImageData")
        if !advancedRawJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let d = advancedRawJSON.data(using: .utf8),
           let extra = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in extra { dict[k] = v }
        }
        var perms: [String: Bool] = [:]
        perms["camera"] = permCamera; perms["microphone"] = permMicrophone
        perms["photoLibrary"] = permPhotoLibrary; perms["location"] = permLocation
        dict["permissions"] = perms
        return dict
    }

    func exportJSONData() -> Data? {
        let dict = exportDictionary()
        return try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
    }

    static func importJSON(_ data: Data) -> PakeProject? {
        if let p = try? JSONDecoder().decode(PakeProject.self, from: data) { return p }
        // Lenient: strip unknown keys by round-tripping through known keys is complex; fallback nil.
        return nil
    }
}

enum ProjectFiles {
    static func projectsRoot() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static func staticDir(for id: UUID) -> URL {
        let dir = projectsRoot().appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("static", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static func downloadsDir() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count == 6 {
            self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        } else {
            self.init(red: 0.42, green: 0.3, blue: 0.95)
        }
    }
}

extension PakeProject {
    enum CodingKeys: String, CodingKey {
        case id, name, bundleId, version, versionCode, description, isPrivate
        case sourceType, url, startPage
        case iconData, iconRoundedCorners
        case splashImageData, splashSeconds, splashBackgroundColor
        case immersive, showNavigationBar, showProgressBar, statusBarStyle, themeColor, backgroundColor
        case orientation, previewDevice, previewWidth, previewHeight
        case pullToRefresh, scrollBounce, showScrollIndicators, safeArea
        case customUserAgent, keepScreenOn, restoreLastPage, singleInstance
        case allowExternalLinksInBrowser, allowDownloads, allowFileUpload, allowJavaScript
        case ignoreSSLErrors, customHeaders, blockPopups
        case customJSAtStart, customJSEnd, customCSS, elementFilters, injectJQuery, injectJSFileName
        case adBlockPreset, japanPreset, darkModePreset, bigTextPreset
        case permCamera, permMicrophone, permPhotoLibrary, permLocation
        case debugMode, advancedRawJSON
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "My App"
        bundleId = try c.decodeIfPresent(String.self, forKey: .bundleId) ?? "com.example.myapp"
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1.0.0"
        versionCode = try c.decodeIfPresent(Int.self, forKey: .versionCode) ?? 1
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        isPrivate = try c.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        sourceType = try c.decodeIfPresent(SourceType.self, forKey: .sourceType) ?? .url
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? "https://example.com"
        startPage = try c.decodeIfPresent(String.self, forKey: .startPage) ?? "index.html"
        iconData = try c.decodeIfPresent(Data.self, forKey: .iconData)
        iconRoundedCorners = try c.decodeIfPresent(Bool.self, forKey: .iconRoundedCorners) ?? true
        splashImageData = try c.decodeIfPresent(Data.self, forKey: .splashImageData)
        splashSeconds = try c.decodeIfPresent(Double.self, forKey: .splashSeconds) ?? 2.0
        splashBackgroundColor = try c.decodeIfPresent(String.self, forKey: .splashBackgroundColor) ?? "#6C4CF1"
        immersive = try c.decodeIfPresent(Bool.self, forKey: .immersive) ?? false
        showNavigationBar = try c.decodeIfPresent(Bool.self, forKey: .showNavigationBar) ?? true
        showProgressBar = try c.decodeIfPresent(Bool.self, forKey: .showProgressBar) ?? true
        statusBarStyle = try c.decodeIfPresent(StatusBarStyle.self, forKey: .statusBarStyle) ?? .dark
        themeColor = try c.decodeIfPresent(String.self, forKey: .themeColor) ?? "#6C4CF1"
        backgroundColor = try c.decodeIfPresent(String.self, forKey: .backgroundColor) ?? "#FFFFFF"
        orientation = try c.decodeIfPresent(OrientationMode.self, forKey: .orientation) ?? .any
        previewDevice = try c.decodeIfPresent(PreviewDevice.self, forKey: .previewDevice) ?? .iPhone
        previewWidth = try c.decodeIfPresent(Double.self, forKey: .previewWidth) ?? 390
        previewHeight = try c.decodeIfPresent(Double.self, forKey: .previewHeight) ?? 844
        pullToRefresh = try c.decodeIfPresent(Bool.self, forKey: .pullToRefresh) ?? false
        scrollBounce = try c.decodeIfPresent(Bool.self, forKey: .scrollBounce) ?? true
        showScrollIndicators = try c.decodeIfPresent(Bool.self, forKey: .showScrollIndicators) ?? true
        safeArea = try c.decodeIfPresent(Bool.self, forKey: .safeArea) ?? true
        customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent) ?? ""
        keepScreenOn = try c.decodeIfPresent(Bool.self, forKey: .keepScreenOn) ?? false
        restoreLastPage = try c.decodeIfPresent(Bool.self, forKey: .restoreLastPage) ?? false
        singleInstance = try c.decodeIfPresent(Bool.self, forKey: .singleInstance) ?? true
        allowExternalLinksInBrowser = try c.decodeIfPresent(Bool.self, forKey: .allowExternalLinksInBrowser) ?? false
        allowDownloads = try c.decodeIfPresent(Bool.self, forKey: .allowDownloads) ?? true
        allowFileUpload = try c.decodeIfPresent(Bool.self, forKey: .allowFileUpload) ?? true
        allowJavaScript = try c.decodeIfPresent(Bool.self, forKey: .allowJavaScript) ?? true
        ignoreSSLErrors = try c.decodeIfPresent(Bool.self, forKey: .ignoreSSLErrors) ?? false
        customHeaders = try c.decodeIfPresent([String: String].self, forKey: .customHeaders) ?? [:]
        blockPopups = try c.decodeIfPresent(Bool.self, forKey: .blockPopups) ?? false
        customJSAtStart = try c.decodeIfPresent(String.self, forKey: .customJSAtStart) ?? ""
        customJSEnd = try c.decodeIfPresent(String.self, forKey: .customJSEnd) ?? ""
        customCSS = try c.decodeIfPresent(String.self, forKey: .customCSS) ?? ""
        elementFilters = try c.decodeIfPresent([String].self, forKey: .elementFilters) ?? []
        injectJQuery = try c.decodeIfPresent(Bool.self, forKey: .injectJQuery) ?? false
        injectJSFileName = try c.decodeIfPresent(String.self, forKey: .injectJSFileName) ?? ""
        adBlockPreset = try c.decodeIfPresent(Bool.self, forKey: .adBlockPreset) ?? false
        japanPreset = try c.decodeIfPresent(Bool.self, forKey: .japanPreset) ?? false
        darkModePreset = try c.decodeIfPresent(Bool.self, forKey: .darkModePreset) ?? false
        bigTextPreset = try c.decodeIfPresent(Bool.self, forKey: .bigTextPreset) ?? false
        permCamera = try c.decodeIfPresent(Bool.self, forKey: .permCamera) ?? false
        permMicrophone = try c.decodeIfPresent(Bool.self, forKey: .permMicrophone) ?? false
        permPhotoLibrary = try c.decodeIfPresent(Bool.self, forKey: .permPhotoLibrary) ?? false
        permLocation = try c.decodeIfPresent(Bool.self, forKey: .permLocation) ?? false
        debugMode = try c.decodeIfPresent(Bool.self, forKey: .debugMode) ?? false
        advancedRawJSON = try c.decodeIfPresent(String.self, forKey: .advancedRawJSON) ?? ""
    }
}

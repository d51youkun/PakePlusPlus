
import Foundation
import UIKit

enum IPAExportError: LocalizedError {
    case noAppBundle
    case zipFailed
    var errorDescription: String? {
        switch self {
        case .noAppBundle: return "アプリバンドルが見つかりません"
        case .zipFailed: return "ZIPの作成に失敗しました"
        }
    }
}

// Minimal store-method ZIP writer with CRC32.
enum ZipWriter {
    static var crcTable: [UInt32] = {
        (0..<256).map { n -> UInt32 in
            var c = UInt32(n)
            for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
            return c
        }
    }()
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for b in data { crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFFFFFF
    }

    static func write(files: [(name: String, data: Data)], to url: URL) throws {
        var out = Data()
        var central = Data()
        for f in files {
            let nameData = Data(f.name.utf8)
            let crc = crc32(f.data)
            let offset = UInt32(out.count)
            func u16(_ v: UInt16) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 2) }
            func u32(_ v: UInt32) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 4) }
            // local header
            out.append(u32(0x04034b50)); out.append(u16(20)); out.append(u16(0x0800))
            out.append(u16(0)); out.append(u16(0)); out.append(u16(0))
            out.append(u32(crc)); out.append(u32(UInt32(f.data.count))); out.append(u32(UInt32(f.data.count)))
            out.append(u16(UInt16(nameData.count))); out.append(u16(0))
            out.append(nameData); out.append(f.data)
            // central header
            central.append(u32(0x02014b50)); central.append(u16(20)); central.append(u16(20)); central.append(u16(0x0800))
            central.append(u16(0)); central.append(u16(0)); central.append(u16(0))
            central.append(u32(crc)); central.append(u32(UInt32(f.data.count))); central.append(u32(UInt32(f.data.count)))
            central.append(u16(UInt16(nameData.count))); central.append(u16(0)); central.append(u16(0))
            central.append(u16(0)); central.append(u16(0)); central.append(u32(0))
            central.append(u32(offset))
            central.append(nameData)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        func u16(_ v: UInt16) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 2) }
        func u32(_ v: UInt32) -> Data { var x = v.littleEndian; return Data(bytes: &x, count: 4) }
        out.append(u32(0x06054b50)); out.append(u16(0)); out.append(u16(0))
        out.append(u16(UInt16(files.count))); out.append(u16(UInt16(files.count)))
        out.append(u32(UInt32(central.count))); out.append(u32(centralOffset)); out.append(u16(0))
        try out.write(to: url)
    }
}

enum IPAExporter {
    static func exportIPA(project: PakeProject) throws -> URL {
        let fm = FileManager.default
        let srcApp = Bundle.main.bundleURL
        guard srcApp.pathExtension == "app" else { throw IPAExportError.noAppBundle }
        let productName = srcApp.deletingPathExtension().lastPathComponent

        let tmp = fm.temporaryDirectory.appendingPathComponent("ipa-\(UUID().uuidString)", isDirectory: true)
        let payload = tmp.appendingPathComponent("Payload", isDirectory: true)
        let dstApp = payload.appendingPathComponent("\(productName).app", isDirectory: true)
        try fm.createDirectory(at: payload, withIntermediateDirectories: true)
        try fm.copyItem(at: srcApp, to: dstApp)

        // strip signature artifacts
        try? fm.removeItem(at: dstApp.appendingPathComponent("_CodeSignature"))
        try? fm.removeItem(at: dstApp.appendingPathComponent("embedded.mobileprovision"))

        // rewrite Info.plist
        let plistURL = dstApp.appendingPathComponent("Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           var plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            plist["CFBundleDisplayName"] = project.name
            plist["CFBundleName"] = project.name
            plist["CFBundleIdentifier"] = project.bundleId
            plist["CFBundleShortVersionString"] = project.version
            plist["CFBundleVersion"] = String(project.versionCode)
            let newData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try newData.write(to: plistURL)
        }

        // pake-config.json (icon/splash binary stripped; splash saved separately)
        if let jsonData = project.exportJSONData() {
            try jsonData.write(to: dstApp.appendingPathComponent("pake-config.json"))
        }

        // static files -> WebFiles/
        let webFiles = dstApp.appendingPathComponent("WebFiles", isDirectory: true)
        try? fm.createDirectory(at: webFiles, withIntermediateDirectories: true)
        let staticDir = ProjectFiles.staticDir(for: project.id)
        if let items = try? fm.contentsOfDirectory(at: staticDir, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.copyItem(at: item, to: webFiles.appendingPathComponent(item.lastPathComponent))
            }
        }

        // icons: replace the 4 classic icon PNGs with resized project icon
        if let iconData = project.iconData, let img = UIImage(data: iconData) {
            let targets: [(String, CGFloat)] = [
                ("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180),
                ("AppIcon76x76@2x.png", 152), ("AppIcon83.5x83.5@2x.png", 167)
            ]
            for (name, px) in targets {
                let renderer = UIGraphicsImageRenderer(size: CGSize(width: px, height: px))
                let rendered = renderer.image { _ in
                    if project.iconRoundedCorners {
                        let rect = CGRect(x: 0, y: 0, width: px, height: px)
                        UIBezierPath(roundedRect: rect, cornerRadius: px * 0.22).addClip()
                    }
                    img.draw(in: CGRect(x: 0, y: 0, width: px, height: px))
                }
                if let png = rendered.pngData() {
                    try? png.write(to: dstApp.appendingPathComponent(name))
                }
            }
        }

        // splash image
        if let splash = project.splashImageData {
            try? splash.write(to: dstApp.appendingPathComponent("splash.png"))
        }

        // collect files under Payload/
        var files: [(name: String, data: Data)] = []
        if let enumerator = fm.enumerator(at: tmp, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let fileURL as URL in enumerator {
                let isDir = (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                if isDir { continue }
                let rel = fileURL.path.replacingOccurrences(of: tmp.path + "/", with: "")
                if rel.hasPrefix("Payload/"), let data = try? Data(contentsOf: fileURL) {
                    files.append((name: rel, data: data))
                }
            }
        }
        guard !files.isEmpty else { throw IPAExportError.zipFailed }
        let safeName = project.name.replacingOccurrences(of: "/", with: "-")
        let outURL = fm.temporaryDirectory.appendingPathComponent("\(safeName).ipa")
        try? fm.removeItem(at: outURL)
        try ZipWriter.write(files: files, to: outURL)
        try? fm.removeItem(at: tmp)
        return outURL
    }
}

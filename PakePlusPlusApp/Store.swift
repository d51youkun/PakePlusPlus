
import Foundation
import SwiftUI

@MainActor
final class ProjectStore: ObservableObject {
    @Published var projects: [PakeProject] = [] {
        didSet { save() }
    }
    private let fileURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("projects.json")
    }()

    init() { load() }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let list = try? JSONDecoder().decode([PakeProject].self, from: data) {
            projects = list
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(projects) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func add(_ p: PakeProject) { projects.append(p) }
    func duplicate(_ p: PakeProject) {
        var copy = p
        copy.id = UUID()
        copy.name = p.name + " のコピー"
        // copy static files
        let src = ProjectFiles.staticDir(for: p.id)
        let dst = ProjectFiles.staticDir(for: copy.id)
        if let items = try? FileManager.default.contentsOfDirectory(at: src, includingPropertiesForKeys: nil) {
            for item in items {
                try? FileManager.default.copyItem(at: item, to: dst.appendingPathComponent(item.lastPathComponent))
            }
        }
        projects.append(copy)
    }
    func delete(_ p: PakeProject) {
        projects.removeAll { $0.id == p.id }
        let dir = ProjectFiles.projectsRoot().appendingPathComponent(p.id.uuidString)
        try? FileManager.default.removeItem(at: dir)
    }
    func update(_ p: PakeProject) {
        if let i = projects.firstIndex(where: { $0.id == p.id }) { projects[i] = p }
    }
}

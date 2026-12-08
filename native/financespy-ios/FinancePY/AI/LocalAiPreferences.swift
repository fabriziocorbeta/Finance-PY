import Foundation

enum LocalAiBackendMode: String, CaseIterable, Identifiable {
    case gpu = "GPU"
    case cpu = "CPU"

    var id: String { rawValue }
}

struct LocalAiModelState: Equatable {
    var enabled: Bool = false
    var modelPath: String? = nil
    var modelName: String? = nil
    var modelSizeBytes: Int64 = 0
    var backendMode: LocalAiBackendMode = .gpu
    var isImporting: Bool = false
    var statusMessage: String? = nil
    var isSdkLinked: Bool = {
        #if canImport(LiteRTLM)
        return true
        #else
        return false
        #endif
    }()
}

@MainActor
final class LocalAiPreferences: ObservableObject {
    static let shared = LocalAiPreferences()

    private enum Keys {
        static let enabled = "local_ai_enabled"
        static let modelPath = "local_ai_model_path"
        static let modelName = "local_ai_model_name"
        static let modelSizeBytes = "local_ai_model_size_bytes"
        static let backendMode = "local_ai_backend_mode"
    }

    private let defaults = UserDefaults.standard

    @Published private(set) var state: LocalAiModelState = LocalAiModelState()

    private init() {
        reload()
    }

    func reload(isImporting: Bool = false, statusMessage: String? = nil) {
        let rawPath = defaults.string(forKey: Keys.modelPath)
        let validPath: String? = if let rawPath, FileManager.default.fileExists(atPath: rawPath) {
            rawPath
        } else {
            nil
        }

        let enabled = defaults.bool(forKey: Keys.enabled) && validPath != nil
        let name = validPath != nil ? defaults.string(forKey: Keys.modelName) : nil
        let size = validPath != nil ? Int64(defaults.integer(forKey: Keys.modelSizeBytes)) : 0
        let backendRaw = defaults.string(forKey: Keys.backendMode) ?? LocalAiBackendMode.gpu.rawValue
        let backend = LocalAiBackendMode(rawValue: backendRaw) ?? .gpu

        state = LocalAiModelState(
            enabled: enabled,
            modelPath: validPath,
            modelName: name,
            modelSizeBytes: size,
            backendMode: backend,
            isImporting: isImporting,
            statusMessage: statusMessage
        )
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.enabled)
        reload()
    }

    func setBackendMode(_ mode: LocalAiBackendMode) {
        defaults.set(mode.rawValue, forKey: Keys.backendMode)
        reload(statusMessage: "Backend local: \(mode.rawValue)")
    }

    func importModel(from sourceURL: URL) async {
        reload(isImporting: true, statusMessage: nil)

        let ext = sourceURL.pathExtension.lowercased()
        guard ["litertlm", "task", "bin"].contains(ext) else {
            reload(isImporting: false, statusMessage: "Seleccioná un archivo .litertlm o .task válido")
            return
        }

        do {
            let copied: (path: String, name: String, size: Int64) = try await Task.detached(priority: .userInitiated) {
                let accessed = sourceURL.startAccessingSecurityScopedResource()
                defer {
                    if accessed { sourceURL.stopAccessingSecurityScopedResource() }
                }

                let fileManager = FileManager.default
                let docs = try fileManager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                let modelsDir = docs.appendingPathComponent("local_ai", isDirectory: true)
                try fileManager.createDirectory(at: modelsDir, withIntermediateDirectories: true)

                if let existing = try? fileManager.contentsOfDirectory(at: modelsDir, includingPropertiesForKeys: nil) {
                    for url in existing {
                        try? fileManager.removeItem(at: url)
                    }
                }

                let safeName = sourceURL.lastPathComponent.replacingOccurrences(
                    of: "[^a-zA-Z0-9._-]",
                    with: "_",
                    options: .regularExpression
                )
                let destURL = modelsDir.appendingPathComponent(safeName)
                try fileManager.copyItem(at: sourceURL, to: destURL)
                let attrs = try fileManager.attributesOfItem(atPath: destURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                return (destURL.path, sourceURL.lastPathComponent, fileSize)
            }.value

            defaults.set(true, forKey: Keys.enabled)
            defaults.set(copied.path, forKey: Keys.modelPath)
            defaults.set(copied.name, forKey: Keys.modelName)
            defaults.set(Int(copied.size), forKey: Keys.modelSizeBytes)

            let msg = state.isSdkLinked
                ? "Modelo \(copied.name) cargado y activado"
                : "Modelo \(copied.name) guardado. Requiere vincular el paquete Swift LiteRTLM en Xcode para inferencia local; mientras tanto usará IA Servidor."
            reload(isImporting: false, statusMessage: msg)
        } catch {
            reload(isImporting: false, statusMessage: "Error al importar modelo: \(error.localizedDescription)")
        }
    }

    func clearModel() {
        if let path = defaults.string(forKey: Keys.modelPath) {
            try? FileManager.default.removeItem(atPath: path)
        }
        defaults.set(false, forKey: Keys.enabled)
        defaults.removeObject(forKey: Keys.modelPath)
        defaults.removeObject(forKey: Keys.modelName)
        defaults.removeObject(forKey: Keys.modelSizeBytes)
        reload(statusMessage: "Modelo local eliminado")
    }
}

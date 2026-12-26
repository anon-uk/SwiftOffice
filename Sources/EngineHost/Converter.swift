import Foundation

/// Runs `qo-convert` as a child process. A damaged file can only take the child down, and
/// everything it allocated goes back to the system when it exits.
public final class Converter {
    private let tool: URL
    public init(tool: URL) { self.tool = tool }

    /// Unpacks an Office file into `folder` as Editor.bin plus media/. Returns the engine's data.
    public func open(_ file: URL, into folder: URL) throws -> Data {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try run(["open", file.path, folder.path])
        EmbeddedFonts.extract(file, into: folder); Models3D.extract(file, into: folder)
        if file.pathExtension.lowercased().hasPrefix("pp") || file.pathExtension.lowercased().hasPrefix("pot") { SlideSounds.extract(file, into: folder) }
        return try Data(contentsOf: folder.appendingPathComponent("Editor.bin"))
    }

    /// Writes the engine's data, with the media already in `folder`, to `file`. The destination
    /// is replaced only once the new file is complete.
    public func save(_ data: Data, from folder: URL, to file: URL, keepFonts: Bool = true, password: String? = nil) throws {
        try data.write(to: folder.appendingPathComponent("Editor.bin"))
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? fm.removeItem(at: scratch) }
        let out = scratch.appendingPathComponent(file.lastPathComponent)
        try run(["save", folder.path, out.path])
        guard let size = try fm.attributesOfItem(atPath: out.path)[.size] as? Int, size > 0 else {
            throw EngineError(description: "The converter wrote an empty file")
        }
        if keepFonts { try EmbeddedFonts.restore(from: folder, into: out) }
        if file.pathExtension.lowercased() == "pptx" { try SlideSounds.restore(from: folder, into: out) }
        try Extras.restore(from: folder, into: out)
        if let password { try OfficeCrypto.encrypt(Data(contentsOf: out), password).write(to: out) }
        if fm.fileExists(atPath: file.path) { _ = try fm.replaceItemAt(file, withItemAt: out) }
        else { try fm.moveItem(at: out, to: file) }
    }

    private func run(_ args: [String]) throws {
        let p = Process(), err = Pipe()
        p.executableURL = tool; p.arguments = args
        p.standardError = err; p.standardOutput = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        try p.run()
        let text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationReason == .uncaughtSignal {
            throw EngineError(description: "This file could not be read: the converter stopped unexpectedly (signal \(p.terminationStatus)).")
        }
        if p.terminationStatus != 0 { throw EngineError(description: text.isEmpty ? "The converter failed" : text) }
    }
}

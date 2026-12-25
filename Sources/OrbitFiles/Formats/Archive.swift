import Compression
import Foundation

/// The zip files inside .xlsx, .docx and .epub. It never trusts a size or a position written in the file.
nonisolated struct Archive: Sendable {
    private struct Entry { let method: Int, packed: Int, size: Int, offset: Int }
    private let data: Data
    private let entries: [String: Entry]
    private static let limit = 512 << 20

    init(_ source: Data) throws {
        // Positions below count from zero, which a slice of data doesn't.
        data = Data(source)
        let bytes = data
        func number(_ at: Int, _ size: Int) -> Int { Self.number(bytes, at, size) }
        let first = max(0, data.count - 65_557)
        guard data.count >= 22, let end = stride(from: data.count - 22, through: first, by: -1).first(where: { number($0, 4) == 0x0605_4B50 }) else {
            throw Unreadable(reason: "The file is damaged or protected with a password.")
        }
        var found: [String: Entry] = [:], at = number(end + 16, 4)
        for _ in 0..<number(end + 10, 2) {
            guard at + 46 <= data.count, number(at, 4) == 0x0201_4B50 else { break }
            let name = number(at + 28, 2), next = at + 46 + name + number(at + 30, 2) + number(at + 32, 2)
            guard at + 46 + name <= data.count else { break }
            found[String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self)] = Entry(method: number(at + 10, 2), packed: number(at + 20, 4), size: number(at + 24, 4), offset: number(at + 42, 4))
            at = next
        }
        entries = found
    }

    private static func number(_ data: Data, _ at: Int, _ size: Int) -> Int {
        guard at >= 0, at + size <= data.count else { return 0 }
        return (0..<size).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
    }

    subscript(name: String) -> Data? {
        guard let entry = entries[name], entry.size <= Self.limit else { return nil }
        let start = entry.offset + 30 + Self.number(data, entry.offset + 26, 2) + Self.number(data, entry.offset + 28, 2)
        guard Self.number(data, entry.offset, 4) == 0x0403_4B50, start + entry.packed <= data.count else { return nil }
        let packed = data[start..<(start + entry.packed)]
        if entry.method == 0 { return Data(packed) }
        guard entry.method == 8 else { return nil }
        guard entry.size > 0 else { return Data() }
        var out = Data(count: entry.size)
        let written = out.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source -> Int in
                guard let from = source.bindMemory(to: UInt8.self).baseAddress, let to = target.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, entry.size, from, entry.packed, nil, COMPRESSION_ZLIB)
            }
        }
        return out.prefix(written)
    }

    /// A small part as a tree. Nothing outside the file is ever loaded.
    func tree(_ name: String) -> XMLElement? {
        self[name].flatMap { try? XMLDocument(data: $0, options: [.nodeLoadExternalEntitiesNever, .nodePreserveWhitespace]) }?.rootElement()
    }

    /// Relations by id: what each r:id in a part points to, as a full path in the archive.
    func relations(of part: String) -> [String: String] {
        let folder = (part as NSString).deletingLastPathComponent, name = (part as NSString).lastPathComponent
        var found: [String: String] = [:]
        for relation in tree("\(folder)/_rels/\(name).rels")?.all("Relationship") ?? [] {
            guard let id = relation["Id"], let target = relation["Target"] else { continue }
            found[id] = relation["TargetMode"] == "External" ? target : Self.join(folder, target)
        }
        return found
    }

    static func join(_ folder: String, _ path: String) -> String {
        if path.hasPrefix("/") { return String(path.dropFirst()) }
        var parts = folder.split(separator: "/").map(String.init)
        for part in path.split(separator: "/") {
            if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(String(part)) }
        }
        return parts.joined(separator: "/")
    }
}

/// Names without their prefix, because each program writes its own.
nonisolated extension XMLElement {
    var elements: [XMLElement] { (children ?? []).compactMap { $0 as? XMLElement } }
    func first(_ name: String) -> XMLElement? { elements.first { $0.localName == name } }
    func all(_ name: String) -> [XMLElement] { elements.flatMap { ($0.localName == name ? [$0] : []) + $0.all(name) } }
    subscript(name: String) -> String? { (attributes ?? []).first { $0.localName == name }?.stringValue }
}

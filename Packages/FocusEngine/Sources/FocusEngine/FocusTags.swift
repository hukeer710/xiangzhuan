import Foundation

/// 标签：这一炉是为了什么，比如学习、读书。
///
/// 记录里存的是 `id`，不是名字，所以改名后以前的记录也跟着改。
public struct FocusTag: Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    /// 删掉了：不再能选，但留着名字，以前的记录还认得出。
    public var isRetired: Bool

    public init(id: String, name: String, isRetired: Bool = false) {
        (self.id, self.name, self.isRetired) = (id, name, isRetired)
    }
}

/// 所有标签，按显示的先后排。
public struct TagBook: Equatable, Sendable {
    public private(set) var tags: [FocusTag]

    /// 一开始就有的几个。id 固定，以后几台设备同步时不会各存一份。
    public static let defaults = TagBook(tags: [
        FocusTag(id: "tag.study", name: "学习"),
        FocusTag(id: "tag.work", name: "工作"),
        FocusTag(id: "tag.reading", name: "阅读"),
        FocusTag(id: "tag.writing", name: "写作"),
    ])
    /// 名字最多几个字：再长，一行放不下。
    public static let nameLimit = 12

    public init(tags: [FocusTag]) { self.tags = tags }

    /// 能选的，不含删掉的。
    public var active: [FocusTag] { tags.filter { !$0.isRetired } }

    /// 删掉的也找得到。没有标签的记录存的是空字符串，返回 nil。
    public func tag(_ id: String) -> FocusTag? { tags.first { $0.id == id } }

    /// 去掉首尾和多余的空白，截到最长。空的返回 nil。
    public static func cleaned(_ name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let short = String(words.prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? nil : short
    }

    /// 加一个。已经有同名的就用那个；同名的以前删掉过，就把它找回来，旧记录也重新归在一起。
    @discardableResult
    public mutating func add(_ name: String, id: String = UUID().uuidString) -> FocusTag? {
        guard let name = Self.cleaned(name) else { return nil }
        if let same = active.first(where: { Self.isSame($0.name, name) }) { return same }
        if let i = tags.firstIndex(where: { Self.isSame($0.name, name) }) {
            var back = tags.remove(at: i)
            (back.name, back.isRetired) = (name, false)
            tags.append(back)
            return back
        }
        let new = FocusTag(id: id, name: name)
        tags.append(new)
        return new
    }

    /// 改名。名字是空的，或者和另一个还在用的标签重了，就不改，返回 false。
    @discardableResult
    public mutating func rename(_ id: String, to name: String) -> Bool {
        guard let name = Self.cleaned(name), let i = tags.firstIndex(where: { $0.id == id }),
              !active.contains(where: { $0.id != id && Self.isSame($0.name, name) }) else { return false }
        tags[i].name = name
        return true
    }

    public mutating func remove(_ id: String) {
        guard let i = tags.firstIndex(where: { $0.id == id }) else { return }
        tags[i].isRetired = true
    }

    /// 把能选的里面第 `source` 个挪到第 `destination` 个前面，和列表拖动给的位置一样。
    public mutating func move(from source: Int, to destination: Int) {
        var shown = active
        guard shown.indices.contains(source), (0...shown.count).contains(destination) else { return }
        let moved = shown.remove(at: source)
        shown.insert(moved, at: destination > source ? destination - 1 : destination)
        tags = shown + tags.filter(\.isRetired)
    }

    private static func isSame(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame }
}

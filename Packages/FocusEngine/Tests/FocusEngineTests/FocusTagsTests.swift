import FocusEngine
import Testing

@Suite("标签")
struct FocusTagsTests {
    @Test func 一开始有四个能选() {
        #expect(TagBook.defaults.active.map(\.name) == ["学习", "工作", "阅读", "写作"])
        #expect(TagBook.defaults.tag("") == nil)
    }

    @Test func 名字去掉多余空白再截短() {
        #expect(TagBook.cleaned("  读  论文\n") == "读 论文")
        #expect(TagBook.cleaned(" \n ") == nil)
        #expect(TagBook.cleaned(String(repeating: "长", count: 30))?.count == TagBook.nameLimit)
    }

    @Test func 加新的排在最后_同名的不重复加() {
        var book = TagBook.defaults
        let r1 = book.add("练字", id: "a")
        #expect(r1?.id == "a")
        #expect(book.active.last?.name == "练字")
        let r2 = book.add(" 学习 ")
        #expect(r2?.id == "tag.study")
        book.add("Code", id: "b")
        let r3 = book.add("code")
        #expect(r3?.id == "b")
        #expect(book.active.count == 6)
        let r4 = book.add("  ")
        #expect(r4 == nil)
    }

    @Test func 改名后还是同一个() {
        var book = TagBook.defaults
        let r5 = book.rename("tag.study", to: "上课")
        #expect(r5)
        #expect(book.tag("tag.study")?.name == "上课")
        let r6 = book.rename("tag.study", to: "工作")
        #expect(!r6)
        let r7 = book.rename("tag.study", to: " ")
        #expect(!r7)
        let r8 = book.rename("没有这个", to: "别的")
        #expect(!r8)
        #expect(book.tag("tag.study")?.name == "上课")
        // 只改大小写或原样存回去，不算和自己重名。
        let r9 = book.rename("tag.study", to: "上课")
        #expect(r9)
    }

    @Test func 删掉后不能选_旧记录还认得出名字() {
        var book = TagBook.defaults
        book.remove("tag.work")
        #expect(book.active.map(\.id) == ["tag.study", "tag.reading", "tag.writing"])
        #expect(book.tag("tag.work")?.name == "工作")
    }

    @Test func 再加同名的就找回原来那个() {
        var book = TagBook.defaults
        book.remove("tag.work")
        let r10 = book.add("工作", id: "new")
        #expect(r10?.id == "tag.work")
        #expect(book.tag("tag.work")?.isRetired == false)
        #expect(book.active.last?.id == "tag.work")
    }

    @Test func 拖动换位置() {
        var book = TagBook.defaults
        book.remove("tag.work")
        // 列表拖动：从第 0 个拖到最后。
        book.move(from: 0, to: 3)
        #expect(book.active.map(\.id) == ["tag.reading", "tag.writing", "tag.study"])
        book.move(from: 2, to: 0)
        #expect(book.active.map(\.id) == ["tag.study", "tag.reading", "tag.writing"])
        book.move(from: 9, to: 0)
        #expect(book.tags.count == 4)
    }
}

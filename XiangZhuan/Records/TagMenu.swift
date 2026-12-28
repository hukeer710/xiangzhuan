import FocusEngine
import SwiftUI

/// 选标签的菜单：首页选这一炉的，详情里改以前的。
struct TagMenu<Label: View>: View {
    @Environment(FocusModel.self) private var focus
    /// 选中的标签 id，空的就是不加标签。
    @Binding var selection: String
    @ViewBuilder var label: Label
    @State private var isManaging = false

    var body: some View {
        Menu {
            Picker("标签", selection: $selection) {
                Text("不加标签").tag("")
                ForEach(choices) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Button("管理标签") { isManaging = true }
        } label: {
            label
        }
        // 固定从上到下，菜单往上弹时顺序也不倒过来。
        .menuOrder(.fixed)
        .sheet(isPresented: $isManaging) { TagsView() }
    }

    /// 能选的，加上这条记录正用着、但已经删掉的那个。
    private var choices: [FocusTag] {
        focus.tags.tags.filter { !$0.isRetired || $0.id == selection }
    }
}

/// 管理标签：点名字就能改，左滑删掉，按住右边的横线拖动换位置。
struct TagsView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @FocusState private var isAdding: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(focus.tags.active) { TagField(tag: $0) }
                        .onDelete { offsets in
                            let shown = focus.tags.active
                            focus.editTags { book in for i in offsets { book.remove(shown[i].id) } }
                        }
                        .onMove { from, to in
                            guard let i = from.first else { return }
                            focus.editTags { $0.move(from: i, to: to) }
                        }
                    TextField("新标签", text: $newName)
                        .focused($isAdding)
                        .submitLabel(.done)
                        .onSubmit {
                            // 加完接着加下一个，不用再点一次。
                            isAdding = TagBook.cleaned(newName) != nil
                            add()
                        }
                } footer: {
                    Text("左滑删除，按住右边的横线拖动排序。删掉的标签不能再选，以前的记录还会写着它。")
                }
            }
            .contentMargins(.top, Gap.pair, for: .scrollContent)
            .navigationTitle("标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        // 写了没按回车就关掉，也算数。
        .onDisappear(perform: add)
        .presentationDetents([.medium, .large])
    }

    private func add() {
        let name = newName
        newName = ""
        focus.editTags { $0.add(name) }
    }
}

/// 一行标签。改到一半不存，离开这一行才存；空的、重名的就恢复原样。
private struct TagField: View {
    @Environment(FocusModel.self) private var focus
    var tag: FocusTag
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Gap.pair) {
            TextField(tag.name, text: $name)
                .focused($isFocused)
                .submitLabel(.done)
                .onAppear { name = tag.name }
                .onChange(of: isFocused) { _, focused in if !focused { save() } }
                .onDisappear(perform: save)
                .accessibilityLabel("标签名字")
            // 按在名字上是改字，拖不动，所以留一块专门用来拖的。
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(minWidth: 44, minHeight: 22, alignment: .trailing)
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }
    }

    private func save() {
        guard name != tag.name else { return }
        focus.editTags { $0.rename(tag.id, to: name) }
        name = focus.tags.tag(tag.id)?.name ?? tag.name
    }
}

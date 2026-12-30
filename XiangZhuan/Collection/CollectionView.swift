import FocusEngine
import SwiftUI

/// 收藏柜：东西摆在书案上看，下面一排左右滑，停在中间圈里的就是选中的那件。
/// 有了的直接用上；还没有的也能看，圈上画着做到了几成。
struct CollectionView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var category = CollectionCategory.mold
    /// 圈里是哪件。
    @State private var ringed: String?
    /// 桌上摆的是哪件：滑过去的不摆，停下来才换。
    @State private var placed: CollectionItem?

    private var items: [CollectionItem] {
        if category == .mold { return [MoldMetal.brass, .silver, .black].flatMap(Self.molds).filter(focus.isShown) }
        // 篆模自带香粉时没得选，只摆这一种。
        if category == .incense, let own = Catalog.ownIncense(of: focus.loadout[.mold]) { return [own] }
        return Catalog.items(in: category)
    }
    private var shown: CollectionItem { items.first { $0.id == ringed } ?? focus.loadout[category] }

    var body: some View {
        NavigationStack {
            DeskPage { clear in
                ItemStageView(item: placed ?? shown, loadout: focus.loadout, clear: clear, scene: focus.scene)
            } panel: {
                VStack(spacing: Gap.group) {
                    details.padding(.horizontal, Gap.block)
                    VStack(spacing: Gap.block) {
                        strip.id(category)
                        tabs
                    }
                }
            }
            .navigationTitle("收藏柜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .tint(.brass)
        .onAppear { ringed = ringed ?? focus.loadout[category].id }
        // 开着收藏柜过了零点，圈里的节日篆模可能收走了。
        .onChange(of: items) { _, new in if !new.contains(where: { $0.id == ringed }) { ringed = focus.loadout[category].id } }
        .task(id: ringed) {
            await MoldModel.prepare(around: ringed, in: items)
            let trial = await focus.scene.loadAssets().trial
            await trial?.prepare(around: ringed, in: items)
            await trial?.kit.prepare(around: ringed, in: items)
        }
        .onDisappear {
            Task {
                let trial = await focus.scene.loadAssets().trial
                trial?.finishBrowsing()
                trial?.kit.finishBrowsing()
            }
        }
        .task(id: shown) {
            // 停稳了再换桌上的，一路滑过去的不用一件件做出来。
            try? await Task.sleep(for: .milliseconds(placed == nil ? 0 : 180))
            guard !Task.isCancelled else { return }
            placed = shown
            if focus.isUnlocked(shown), focus.loadout[shown.category] != shown { focus.equip(shown) }
        }
    }

    // MARK: - 圈里的这件

    private var details: some View {
        let hint = Unlocks.hint(for: shown, focus.practice)
        // 节日里开放的，写着怎么留下来，但不上锁。
        return VStack(spacing: Gap.pair) {
            Text(shown.name).textLevel(.hero)
            HStack(spacing: Gap.tight) {
                if !focus.isUnlocked(shown) { Image(systemName: "lock.fill").imageScale(.small) }
                Text(hint ?? shown.minutes.map { "\($0.lowerBound)–\($0.upperBound) 分钟" } ?? shown.detail ?? "")
                    // 平时只占一行，换一件时下面不会上下跳；字调得很大时一行放不下，才折行。
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8)
            }
            .font(TextLevel.note.font)
            .foregroundStyle(.secondary)
            .inked(TextLevel.note.em)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 分类

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Gap.pair) {
                    ForEach(CollectionCategory.allCases, id: \.self) { tab(for: $0, proxy) }
                }
                .padding(.horizontal, Gap.block)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(category, anchor: .center) }
        }
    }

    private func tab(for each: CollectionCategory, _ proxy: ScrollViewProxy) -> some View {
        // 节日的篆模要等日子，能用的时候才算进总数。
        let items = Catalog.items(in: each).filter { !$0.isSeasonal || focus.isUnlocked($0) }
        let owned = items.filter(focus.isUnlocked).count
        let isCurrent = each == category
        return Button {
            // 架子直接换，不做过渡：旧的那架淡出时还能点到。
            category = each
            ringed = focus.loadout[each].id
            withAnimation(.snappy) { proxy.scrollTo(each, anchor: .center) }
        } label: {
            HStack(spacing: Gap.tight) {
                Text(each.title).fontWeight(isCurrent ? .semibold : .regular)
                Text("\(owned)/\(items.count)")
                    .font(.caption.monospacedDigit())
                    .opacity(0.7)
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .foregroundStyle(isCurrent ? AnyShapeStyle(.black) : AnyShapeStyle(.primary))
            .background(isCurrent ? AnyShapeStyle(.orange) : AnyShapeStyle(.white.opacity(0.08)), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .id(each)
        .accessibilityLabel("\(each.title)，有 \(owned) 件，共 \(items.count) 件")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    // MARK: - 架子

    private var strip: some View {
        let tally = Unlocks.tally(shown, focus.practice)
        return RingStrip(
            items: items, ringed: $ringed,
            progress: focus.isUnlocked(shown) ? 1 : Double(tally.done) / Double(max(tally.goal, 1)),
            isLocked: { !focus.isUnlocked($0) }, spoken: { Self.spoken($0, focus) }
        )
    }

    private static func molds(of metal: MoldMetal) -> [CollectionItem] {
        Catalog.items(in: .mold)
            .filter { Appearance.mold($0).metal == metal }
            .sorted { ($0.minutes?.lowerBound ?? 0) < ($1.minutes?.lowerBound ?? 0) }
    }

    private static func spoken(_ item: CollectionItem, _ focus: FocusModel) -> String {
        var parts = [item.name]
        if let range = item.minutes { parts.append("\(range.lowerBound) 到 \(range.upperBound) 分钟") }
        if let hint = Unlocks.hint(for: item, focus.practice) {
            parts.append(focus.isUnlocked(item) ? hint : "未解锁，\(hint)")
        }
        if focus.loadout[item.category] == item { parts.append("使用中") }
        return parts.joined(separator: "，")
    }
}

/// 收藏品的小图：篆模直接画走线，其余是真实模型的截图，由 `Tools/shoot_thumbnails.sh` 拍摄。
struct ItemIcon: View {
    var item: CollectionItem
    var size: CGFloat = 64

    var body: some View {
        Group {
            if item.category == .mold {
                // 按真实比例画，大小一眼看得出来；最大的一块差不多占满。
                let pattern = Appearance.mold(item)
                SealFace(pattern: pattern, size: CGFloat(pattern.diameter) * 5.3 * size)
            } else if let image = Self.image(for: item) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "archivebox")
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.08 + 6))
        .accessibilityHidden(true)
    }

    private static func image(for item: CollectionItem) -> UIImage? {
        Bundle.main.url(forResource: "thumb_\(item.id)", withExtension: "jpg")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

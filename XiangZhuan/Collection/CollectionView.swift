import FocusEngine
import SwiftUI

/// 收藏柜：上面的展台看一件，下面按类挑。点图是看，按"换上"才换；没解锁的也能看，写明还差什么。
struct CollectionView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var category = CollectionCategory.mold
    /// 展台上的那件。没点过就是正在用的那件。
    @State private var picked: CollectionItem?

    private var shown: CollectionItem {
        if let picked, picked.category == category { picked } else { focus.loadout[category] }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                if typeSize.isAccessibilitySize {
                    // 字很大时上下都固定就没地方挑了，整页一起滚；点了哪件，回到上面看。
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 16) {
                                tabs
                                stage(height: 220).id("stage")
                                details
                                shelf { proxy.scrollTo("stage", anchor: .top) }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        stage(height: min(max(space.size.height * 0.33, 170), 320))
                        details
                        tabs
                        ScrollView { shelf {} }
                            .id(category)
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
        .tint(Color(red: 0.80, green: 0.52, blue: 0.25))
    }

    // MARK: - 展台

    private func stage(height: CGFloat) -> some View {
        ItemStageView(item: shown, loadout: focus.loadout, scene: focus.scene)
            .frame(height: height)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "rotate.3d")
                    .foregroundStyle(.white.opacity(0.45))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .padding(12)
                    .accessibilityHidden(true)
            }
            .clipShape(.rect(cornerRadius: 20))
            .padding(.horizontal, 16)
    }

    /// 展台上这件的名字、说明，和能不能换上。
    private var details: some View {
        let item = shown
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.title3.bold())
                if item.category == .mold {
                    Text(MoldPicker.measure(item))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                // 留够两行，别的类再补上篆模多出来的那行，换着看时下面不会跳。
                Text(item.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 8 : 2, reservesSpace: !typeSize.isAccessibilitySize)
                if item.category != .mold, !typeSize.isAccessibilitySize {
                    Text(" ").font(.caption).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            status(item)
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private func status(_ item: CollectionItem) -> some View {
        if let hint = Unlocks.hint(for: item, focus.practice) {
            let tally = Unlocks.tally(item, focus.practice)
            VStack(alignment: .leading, spacing: 6) {
                Label(hint, systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(tally.done), total: Double(tally.goal))
                    .tint(.orange)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 140)
        } else if focus.loadout[item.category] == item {
            Label("使用中", systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
                .frame(minHeight: 44)
        } else {
            Button("换上") { focus.equip(item) }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityLabel("换上\(item.name)")
        }
    }

    // MARK: - 分类

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(CollectionCategory.allCases, id: \.self) { tab(for: $0, proxy) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func tab(for each: CollectionCategory, _ proxy: ScrollViewProxy) -> some View {
        let items = Catalog.items(in: each)
        let owned = items.filter(focus.isUnlocked).count
        let isCurrent = each == category
        return Button {
            // 架子直接换，不做过渡：旧的那架淡出时还能点到。
            category = each
            picked = nil
            withAnimation(.snappy) { proxy.scrollTo(each, anchor: .center) }
        } label: {
            HStack(spacing: 5) {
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

    /// 这一类的全部东西。篆模按黄铜、白铜、乌铜分开，每档从小到大；别的照目录的顺序。
    private func shelf(onPick: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(Self.note(category))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if category == .mold {
                ForEach([MoldMetal.brass, .silver, .black], id: \.self) { metal in
                    Text(metal.title)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    grid(Self.molds(of: metal), onPick)
                }
            } else {
                grid(Catalog.items(in: category), onPick)
            }
            summary
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
    }

    private func grid(_ items: [CollectionItem], _ onPick: @escaping () -> Void) -> some View {
        let least: CGFloat = typeSize.isAccessibilitySize ? 150 : 100
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 12, alignment: .top)], spacing: 14) {
            ForEach(items) { item in
                Button {
                    picked = item
                    withAnimation(.snappy) { onPick() }
                } label: {
                    tile(item)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.spoken(item, focus))
                .accessibilityAddTraits(item == shown ? .isSelected : [])
            }
        }
    }

    private func tile(_ item: CollectionItem) -> some View {
        let isLocked = !focus.isUnlocked(item)
        let isInUse = focus.loadout[item.category] == item
        return VStack(spacing: 5) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    // 没解锁的也要看得清样子，才知道自己在攒什么。
                    GeometryReader { ItemIcon(item: item, size: $0.size.width) }
                        .saturation(isLocked ? 0.45 : 1)
                        .opacity(isLocked ? 0.6 : 1)
                }
                .overlay(alignment: .topTrailing) {
                    if isLocked || isInUse {
                        Image(systemName: isLocked ? "lock.fill" : "checkmark")
                            .font(.caption2.bold())
                            // 圆底大小是固定的，图标不跟着大字号长出去。
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .foregroundStyle(isLocked ? .white : .black)
                            .frame(width: 24, height: 24)
                            .background(isLocked ? AnyShapeStyle(.black.opacity(0.6)) : AnyShapeStyle(.orange), in: .circle)
                            .padding(6)
                            // 勾号自带"已选中"的读屏标记，和正在看的那件混在一起。
                            .accessibilityHidden(true)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(.white, lineWidth: item == shown ? 2.5 : 0)
                }
            Text(item.name)
                .font(.footnote)
                .foregroundStyle(isLocked ? .secondary : .primary)
                .multilineTextAlignment(.center)
            if let range = item.minutes {
                Text("\(range.lowerBound)–\(range.upperBound) 分")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }

    /// 一共攒了多少，和最近能得到的一件。
    private var summary: some View {
        let practice = focus.practice
        let time = practice.minutes < 60 ? "\(practice.minutes) 分钟" : "\(practice.minutes / 60) 小时"
        return VStack(alignment: .leading, spacing: 4) {
            Text("收藏 \(Catalog.all.filter(focus.isUnlocked).count)/\(Catalog.all.count) · 亲手打 \(practice.handmade) 炉 · 专注 \(time)")
            if let next = Unlocks.next(practice), let hint = Unlocks.hint(for: next, practice) {
                Text("\(hint)，得到「\(next.name)」")
            } else {
                Text("全部收齐了")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    private static func molds(of metal: MoldMetal) -> [CollectionItem] {
        Catalog.items(in: .mold)
            .filter { Appearance.mold($0).metal == metal }
            .sorted { ($0.minutes?.lowerBound ?? 0) < ($1.minutes?.lowerBound ?? 0) }
    }

    /// 这类东西是怎么攒出来的。
    private static func note(_ category: CollectionCategory) -> String {
        switch category {
        case .mold: "进阶的图案，要先把同样大小的篆模烧熟：黄铜是基础，白铜、乌铜一档比一档难得。"
        case .censer, .incense: "香炉和香粉，用专注的时间来换。"
        default: "工具要亲手打香篆才能得到，快速打篆不算。"
        }
    }

    private static func spoken(_ item: CollectionItem, _ focus: FocusModel) -> String {
        var parts = [item.name]
        if let range = item.minutes { parts.append("\(range.lowerBound) 到 \(range.upperBound) 分钟") }
        if let hint = Unlocks.hint(for: item, focus.practice) {
            parts.append("未解锁，\(hint)")
        } else if focus.loadout[item.category] == item {
            parts.append("使用中")
        }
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

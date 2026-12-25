import FocusEngine
import SwiftUI

/// 收藏柜：篆模、香炉、香粉和六样工具，点一下已解锁的就换上；没解锁的写明还差什么。
struct CollectionView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    progressHeader
                        .listRowBackground(Color.clear)
                }
                ForEach(CollectionCategory.allCases, id: \.self) { category in
                    Section {
                        ForEach(Self.items(category)) { item in
                            row(item)
                        }
                    } header: {
                        Text(category.title)
                    } footer: {
                        if let note = Self.note(category) { Text(note) }
                    }
                }
            }
            .contentMargins(.top, 4, for: .scrollContent)
            .navigationTitle("收藏柜")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    /// 篆模按黄铜、白铜、乌铜分三档，每档从小到大；别的照目录的顺序。
    private static func items(_ category: CollectionCategory) -> [CollectionItem] {
        let all = Catalog.items(in: category)
        guard category == .mold else { return all }
        return all.sorted {
            (Appearance.mold($0).metal.rawValue, $0.minutes?.lowerBound ?? 0) < (Appearance.mold($1).metal.rawValue, $1.minutes?.lowerBound ?? 0)
        }
    }

    /// 每类东西是怎么攒出来的，在各类的第一处说一次。
    private static func note(_ category: CollectionCategory) -> String? {
        switch category {
        case .mold: "进阶的图案，要先把同样大小的篆模烧熟：黄铜是基础，白铜、乌铜一档比一档难得。"
        case .censer: "香炉和香粉，用专注的时间来换。"
        case .shovel: "六样工具，要亲手打香篆才能得到，快速打篆不算。"
        default: nil
        }
    }

    private var progressHeader: some View {
        let practice = focus.practice
        return VStack(spacing: 12) {
            HStack {
                stat("\(practice.handmade)", "亲手打的炉数")
                stat(practice.minutes < 60 ? "\(practice.minutes) 分钟" : "\(practice.minutes / 60) 小时", "一共专注")
                stat("\(Catalog.all.filter(focus.isUnlocked).count)/\(Catalog.all.count)", "收藏")
            }
            if let next = Unlocks.next(practice), let hint = Unlocks.hint(for: next, practice) {
                Text("\(hint)，得到「\(next.name)」")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("全部收齐了")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func row(_ item: CollectionItem) -> some View {
        if focus.isUnlocked(item) {
            Button { focus.equip(item) } label: { face(item, unlocked: true) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(focus.loadout[item.category] == item ? .isSelected : [])
        } else {
            // 没解锁的也要看得清样子，才知道自己在攒什么。
            face(item, unlocked: false)
                .accessibilityElement(children: .combine)
        }
    }

    private func face(_ item: CollectionItem, unlocked: Bool) -> some View {
        HStack(spacing: 14) {
            ItemIcon(item: item)
                .saturation(unlocked ? 1 : 0.55)
                .opacity(unlocked ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .foregroundStyle(unlocked ? .primary : .secondary)
                if item.category == .mold {
                    Text(MoldPicker.caption(item).split(separator: " · ").dropFirst().joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(unlocked ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                if let hint = Unlocks.hint(for: item, focus.practice) {
                    let tally = Unlocks.tally(item, focus.practice)
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: Double(tally.done), total: Double(tally.goal))
                        .tint(.orange)
                        .frame(maxWidth: 150)
                } else {
                    Text(item.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if focus.loadout[item.category] == item {
                Image(systemName: "checkmark")
                    .foregroundStyle(.orange)
                    .fontWeight(.semibold)
            } else if !unlocked {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

/// 收藏品的小图：篆模直接画走线，其余是真实模型的截图，由 `Tools/shoot_thumbnails.sh` 拍摄。
struct ItemIcon: View {
    var item: CollectionItem

    var body: some View {
        Group {
            if item.category == .mold {
                // 按真实比例画，大小一眼看得出来。
                let pattern = Appearance.mold(item)
                SealFace(pattern: pattern, size: CGFloat(pattern.diameter) * 340)
            } else if let image = Self.image(for: item) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "archivebox")
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 64, height: 64)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private static func image(for item: CollectionItem) -> UIImage? {
        Bundle.main.url(forResource: "thumb_\(item.id)", withExtension: "jpg")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }
}

import SwiftUI

/// 使用说明，在设置里看。第一次怎么打香篆由新手引导示范，见 `GuideLayer`。
struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 480

    var body: some View {
        ScrollView {
            VStack(spacing: Gap.group) {
                Text("使用说明").textLevel(.title)
                VStack(alignment: .leading, spacing: Gap.block + Gap.tight) {
                    row("hand.draw", "打香篆", "按提示亲手打好一炉香，点燃后开始计时。")
                    row("flame", "留在这里", "香燃烧时，切到其他 App 超过 15 秒，香会熄灭。")
                    row("lock", "可以锁屏", "锁屏后继续燃烧，锁屏界面显示剩余时间。手机需要设置锁屏密码。")
                    row("bell", "通知", "离开 App、香烧完或熄灭时提醒。")
                }
                Button { dismiss() } label: { Text("知道了").frame(maxWidth: .infinity) }
                .fontWeight(.semibold)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(.horizontal, Gap.group)
            .padding(.top, Gap.group)
            .padding(.bottom, Gap.pair)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .tint(.brass)
        // 正好放得下。字调得很大时占满，可以往下翻。
        .presentationDetents([.height(height)])
    }

    private func row(_ icon: String, _ name: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: Gap.block) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Gap.tight) {
                Text(name).font(TextLevel.name.font)
                Text(note).font(TextLevel.note.font).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

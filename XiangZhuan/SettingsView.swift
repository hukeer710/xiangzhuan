import SwiftUI

/// 设置：声音的总开关、两种音量、背景声，最后是使用说明、反馈和版本号。
struct SettingsView: View {
    @Environment(FocusModel.self) private var focus
    @Environment(\.dismiss) private var dismiss
    @State private var showHelp = false

    var body: some View {
        @Bindable var focus = focus
        NavigationStack {
            List {
                Section {
                    Toggle("声音", isOn: $focus.isSoundOn)
                }
                Section("音量") {
                    VolumeRow(name: "背景声", value: $focus.backgroundVolume, onSample: focus.tryBackground)
                        .disabled(focus.background == .none)
                    VolumeRow(name: "打香篆", value: $focus.ritualVolume, onSample: focus.tryRitualSound)
                }
                .disabled(!focus.isSoundOn)
                Section {
                    ForEach(BackgroundSound.allCases, id: \.self) { row($0) }
                } header: {
                    Text("背景声")
                } footer: {
                    Text("香燃烧时播放，中途也可以更换。点选即可试听，打香篆时除外。")
                }
                .disabled(!focus.isSoundOn)
                // 反馈要打开浏览器，香烧着时一去就灭了，所以这时不显示。
                if !focus.isInSession { about }
            }
            .contentMargins(.top, Gap.pair, for: .scrollContent)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .tint(.brass)
        .sheet(isPresented: $showHelp) { HelpView() }
        .onDisappear { focus.stopTryingSound() }
    }

    private var about: some View {
        Section {
            Button("使用说明") { showHelp = true }.foregroundStyle(.primary)
            Link("反馈问题", destination: AppVersion.feedback).foregroundStyle(.primary)
            LabeledContent("版本", value: AppVersion.current)
        } header: {
            Text("关于")
        } footer: {
            Text("反馈在 GitHub 上提交，需要登录。通过 TestFlight 安装时，也可以截屏后直接发送反馈。")
        }
    }

    private func row(_ sound: BackgroundSound) -> some View {
        let isChosen = sound == focus.background
        return Button { focus.background = sound } label: {
            HStack {
                Text(sound.name)
                Spacer()
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        // 留着系统按下和停用时的样子，只是字不用强调色。
        .foregroundStyle(focus.isSoundOn ? .primary : .tertiary)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// 一行音量。松手时放一下，听听够不够响。
private struct VolumeRow: View {
    var name: String
    @Binding var value: Double
    var onSample: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: Gap.block) {
            Text(name).foregroundStyle(isEnabled ? .primary : .tertiary)
            Slider(value: $value, in: 0...1) { Text(name) } onEditingChanged: { if !$0 { onSample() } }
                .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
        }
    }
}

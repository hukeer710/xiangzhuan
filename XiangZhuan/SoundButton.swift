import SwiftUI

/// 右上角的喇叭：点一下开关声音，长按打开声音设置。打香篆和香燃烧时没有菜单，就从这里进。
struct SoundButton: View {
    @Environment(FocusModel.self) private var focus
    var onSettings: () -> Void

    var body: some View {
        @Bindable var focus = focus
        Image(systemName: focus.isSoundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
            .contentTransition(.symbolEffect(.replace))
            .topButton()
            .foregroundStyle(.secondary)
            .onTapGesture { focus.isSoundOn.toggle() }
            .onLongPressGesture(minimumDuration: 0.4, perform: onSettings)
            .accessibilityRepresentation {
                Toggle("声音", isOn: $focus.isSoundOn)
                    .accessibilityAction(named: "声音设置", onSettings)
            }
    }
}

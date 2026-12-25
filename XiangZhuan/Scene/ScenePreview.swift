#if DEBUG
import FocusEngine
import Foundation

/// 调画面用：启动参数直接指定场景的样子，不用真的打一炉香。只在调试版里有。
///
/// 例：`-scenePreview "censer.li mold.fu incense.agar tamper.fan burn=0.4"`
/// - 收藏品 id：换上对应的炉、香、模具、工具
/// - `burn=0.4`：烧到四成；`out=0.4`：烧到四成时灭了；`done`：烧完
/// - `rough`：没动过的旧灰；`ready`：香篆打好了；`mold=0`：模具放在灰上
/// - `loosen= press= sweep= place= pour= level= tap= lift= light=`：打香篆的某一步做到几成
/// - `old`：灰面上还留着上一炉的香篆（配合 `loosen=` 或单独用）；`haste=1`：提模具提得太急
/// - `shot=rest|work|burn`：镜头位置；`show=tamper`：只摆这一类的工具
enum ScenePreview {
    /// 参数里有 `clean` 时不显示文字和按钮，拍收藏柜缩略图用。
    static let isClean = UserDefaults.standard.string(forKey: "scenePreview")?.contains("clean") ?? false

    /// `show=tamper`：只摆这一类的工具，给收藏柜拍缩略图。
    static let showcase: CollectionCategory? = UserDefaults.standard.string(forKey: "scenePreview")?
        .split(separator: " ").first { $0.hasPrefix("show=") }.flatMap { CollectionCategory(rawValue: String($0.dropFirst(5))) }

    /// 预览用自己的一份灰和粉。
    @MainActor static let table = RitualTable()

    @MainActor static let state: SceneState? = {
        guard let text = UserDefaults.standard.string(forKey: "scenePreview") else { return nil }
        var state = SceneState()
        var loadout = Loadout()
        var step: Ritual.Step?
        var isOld = false
        for word in text.split(separator: " ").map(String.init) {
            if let item = Catalog.item(id: word) { loadout.equip(item); continue }
            let parts = word.split(separator: "=").map(String.init)
            let value = parts.count > 1 ? Float(parts[1]) ?? 0 : 0
            switch parts[0] {
            case "burn": state.burnProgress = Double(value); state.isBurning = true; state.shot = .burn
            case "out": state.burnProgress = Double(value); state.shot = .burn
            case "done": state.burnProgress = 1; state.shot = .burn
            case "rough": state.isAshSmooth = false; state.showsIncense = false
            case "mold": step = .placeMold; state.stepProgress = 1 - value
            case "loosen": step = .loosenAsh; state.stepProgress = value
            case "press": step = .pressAsh; state.stepProgress = value
            case "sweep": step = .sweepRim; state.stepProgress = value
            case "place": step = .placeMold; state.stepProgress = value
            case "pour": step = .pourPowder; state.stepProgress = value
            case "level": step = .levelPowder; state.stepProgress = value
            case "tap": step = .tapMold; state.stepProgress = value
            case "lift": step = .liftMold; state.stepProgress = value
            case "light": step = .lightIncense; state.stepProgress = value
            case "old": isOld = true
            case "haste": state.haste = value
            case "ready": state.shot = .work
            case "shot": state.shot = parts.last == "work" ? .work : parts.last == "burn" ? .burn : .rest
            default: break
            }
        }
        state.look = SceneLook(loadout)
        if let step {
            let haste = state.haste
            state = .ritual(step, progress: Double(state.stepProgress), oldSeal: isOld ? 1 : nil, look: state.look)
            state.haste = haste
            table.rehearse(step, to: state.stepProgress, look: state.look, isPressed: isOld)
        } else if isOld {
            (state.isAshSmooth, state.showsIncense, state.burnProgress) = (false, true, 1)
            table.reset(mold: state.look.mold, isPressed: true)
        }
        return state
    }()
}
#endif

import FocusEngine
import IncenseGeometry
import simd

/// 案上正在发生的事：手在哪儿、炉子转到了哪儿、灰和粉被弄成了什么样。
///
/// `FocusModel` 把手指的位置交进来，这里去拨灰、转盘、撒粉，并算出这一步做了多少；
/// 3D 场景每帧来看一眼，把改动过的地方画出来。画面和进度用的是同一份灰，所以看到哪里没弄好，就真的是哪里没弄好。
///
/// 手的位置都按桌面算。炉子会转，落到灰面上时再换算。
@MainActor
final class RitualTable {
    struct Hand {
        /// 工具尖端在桌面上方的位置：(x, z)。
        var point: SIMD2<Float> = [0.030, 0.036]
        var isDown = false
        /// 最近在往哪个方向走，单位向量。
        var heading: SIMD2<Float> = [-0.6, -0.8]
        /// 每秒走多远（米），平滑过。
        var speed: Float = 0
    }

    private(set) var hand = Hand()
    private(set) var turntable = Turntable()
    private(set) var tools = ToolSet()
    private(set) var ash = AshBed(isPressed: false)
    private(set) var rim = RimDust()
    private(set) var powder: PowderBed?
    private(set) var mold = SealPattern.lian
    private(set) var path = SealPattern.lian.path
    var outline: MoldOutline { mold.outline }

    /// 压灰和扫沿时，一只手拨转盘，另一只手拿着工具停在原处。手指第一次拨动转盘后，工具才落下来。
    private(set) var isToolDown = false
    /// 拿灰押的手，正往外送到哪儿了。
    private(set) var pressing = PressingHand()
    /// 正在做的一步。
    private var working: Ritual.Step?

    /// 香匙里还剩多少粉，0...1。抬手会再舀一勺。
    private(set) var spoonful: Float = 1
    /// 一共敲了几下模具。场景看到变了就播放一次敲击。
    private(set) var taps = 0
    /// 上一炉的香篆分成这么多小段，被香箸拨到的就散进灰里。
    static let sealParts = 200
    private(set) var isSealBroken = [Bool](repeating: false, count: sealParts)
    /// 换了一炉就加一，场景据此整个重画。
    private(set) var generation = 0

    /// 场景每帧叫一次，用来推进"停住"的计时和收尾动画。
    var onFrame: ((Float) -> Void)?

    private var travelled: Float = 0
    /// 刚做完的一步还在收尾：剩下的零头慢慢弄平。
    private var settling: Ritual.Step?

    // MARK: - 开始

    /// - Parameter isPressed: 上一炉的灰面还在（刚烧完接着打）。
    func reset(mold: SealPattern, isPressed: Bool) {
        self.mold = mold
        path = mold.path
        ash = AshBed(isPressed: isPressed)
        rim = RimDust()
        powder = nil
        hand = Hand()
        spoonful = 1
        pressing = PressingHand()
        isToolDown = false
        working = nil
        isSealBroken = .init(repeating: false, count: Self.sealParts)
        settling = nil
        generation += 1
    }

    func use(_ tools: ToolSet) {
        self.tools = tools
        turntable.glide = tools.turntable.glide
    }

    // MARK: - 转盘

    /// 这几步是靠转炉子做的，手指拨的是转盘。
    static func isSpun(_ step: Ritual.Step) -> Bool { step == .pressAsh || step == .sweepRim }

    /// 拿工具的手在桌子的哪一边：右手，略靠近自己。从 +x 转向 +z 的角度。
    private static let toolSide: Float = 0.42
    /// 羽尘搭在炉沿的哪里。
    static let featherAngle: Float = 1.02

    /// 灰押对着桌面的哪个方向。圆片朝着拿柄的手往外送；扇面的柄在扇心，扇面伸向对面。
    var bladeAngle: Float {
        if case .fan = tools.tamper.blade { Self.toolSide + .pi } else { Self.toolSide }
    }

    /// 灰押底下的灰有多高。
    var ashUnderBlade: Float {
        ash.height(under: tools.tamper.blade, angle: bladeAngle + turntable.angle, reach: pressing.reach)
    }

    func grabTurntable() { turntable.grab() }
    func dragTurntable(from a: SIMD2<Float>, to b: SIMD2<Float>) { turntable.drag(from: a, to: b) }
    func releaseTurntable() { turntable.release() }
    func faceFront() { turntable.faceFront() }

    /// 炉子从 `angle` 转过 `turn`，工具不动，灰面自己从工具底下过去。
    private func spun(_ step: Ritual.Step, from angle: Float, turn: Float) {
        switch step {
        case .pressAsh: pressing.turn(turn, blade: tools.tamper.blade, ash: &ash, angle: bladeAngle + angle)
        case .sweepRim: rim.sweep(from: Self.featherAngle + angle, turn: turn, reach: tools.feather.reach)
        default: break
        }
    }

    // MARK: - 手

    func touchDown(_ step: Ritual.Step, at p: SIMD2<Float>) {
        working = step
        hand.isDown = true
        if Self.isSpun(step) {
            hand.point = p
            isToolDown = true
            turntable.grab()
            return
        }
        hand.point = reach(step, p)
        if step == .pourPowder { spoonful = 1; spoonTilt = 0; pouredTo = isPlaying ? nil : hand.point }
    }

    func liftHand() {
        hand.isDown = false
        pouredTo = nil
        turntable.release()
    }

    /// 手移到 `p`，沿途做这一步该做的事。
    func move(_ step: Ritual.Step, to p: SIMD2<Float>) {
        if Self.isSpun(step) {
            turntable.drag(from: hand.point, to: p)
            hand.point = p
            return
        }
        let start = hand.point, end = reach(step, p)
        let distance = simd_distance(start, end)
        guard distance > 0.0002 else { return }
        hand.point = end
        travelled += distance
        // 方向取一小段路的平均，免得手一抖工具就乱转。
        let k = min(distance / 0.010, 1)
        let turned = simd_mix(hand.heading, (end - start) / distance, SIMD2(repeating: k))
        if simd_length(turned) > 0.05 { hand.heading = simd_normalize(turned) }

        let from = turntable.toAsh(start), to = turntable.toAsh(end)
        switch step {
        case .loosenAsh:
            ash.stir(from: from, to: to, spread: tools.chopsticks.spread)
            breakSeal(from: from, to: to)
        case .pourPowder:
            // 手撒的时候按时间出粉，在 `frame` 里；这里只管自动演示，走一趟正好填满。
            if isPlaying { powder?.pour(from: from, to: to, radius: tools.spoon.spill) }
        case .levelPowder:
            powder?.scrape(from: from, to: to, halfWidth: tools.shovel.halfWidth)
        default:
            break
        }
    }

    /// 工具够得到的范围。
    private func reach(_ step: Ritual.Step, _ p: SIMD2<Float>) -> SIMD2<Float> {
        let r = simd_length(p)
        let limit: Float = switch step {
        case .loosenAsh: 0.090
        case .pourPowder, .levelPowder: outline.half.x
        default: 0.105
        }
        return r > limit ? p / r * limit : p
    }

    private func breakSeal(from a: SIMD2<Float>, to b: SIMD2<Float>) {
        let line = b - a, length = max(simd_length_squared(line), 1e-9)
        for k in 0..<Self.sealParts where !isSealBroken[k] {
            let q = path.point(at: (Float(k) + 0.5) / Float(Self.sealParts))
            let t = min(max(simd_dot(q - a, line) / length, 0), 1)
            if simd_distance(q, a + line * t) < 0.0085 + 0.003 * tools.chopsticks.spread { isSealBroken[k] = true }
        }
    }

    func tap(at p: SIMD2<Float>) {
        let r = simd_length(p), limit = outline.half.x - 0.004
        hand.point = r > limit ? p / r * limit : p
        taps += 1
    }

    /// 香篆的起头，在桌面上方的哪里。
    var sealHead: SIMD2<Float> { turntable.toDesk(path.point(at: 0)) }
    /// 线香的火头是不是正停在香篆的起头上。
    var isAtSealHead: Bool { hand.isDown && simd_distance(hand.point, sealHead) < 0.012 }

    // MARK: - 进度

    /// 香粉撒到哪里了；没在撒就是 nil。
    private var pouredTo: SIMD2<Float>?
    /// 匙倾过去了多少，0...1。
    private var spoonTilt: Float = 0
    /// 正在自动演示，不是手在动。
    private var isPlaying = false

    /// 手上使了多少劲，0...1。给声音和震动用。
    private(set) var effort: Float = 0

    /// 这一步做了多少，0...1。只有"做活"的步骤有意义。
    func progress(_ step: Ritual.Step) -> Double {
        let f: Float = switch step {
        case .loosenAsh: ash.stirredFraction / AshBed.looseEnough
        case .pressAsh: ash.pressedFraction / AshBed.flatEnough
        case .sweepRim: rim.cleanFraction / RimDust.cleanEnough
        case .pourPowder: (powder?.coveredFraction ?? 0) / PowderBed.coveredEnough
        case .levelPowder: (powder?.clearedFraction ?? 0) / PowderBed.clearedEnough
        default: 0
        }
        return Double(min(max(f, 0), 1))
    }

    /// 一步做完：收拾零头，并为下一步备好东西。
    func finish(_ step: Ritual.Step) {
        finishSettling()
        working = nil
        isToolDown = false
        switch step {
        case .loosenAsh:
            isSealBroken = .init(repeating: true, count: Self.sealParts)
        case .pressAsh, .levelPowder:
            settling = step
        case .sweepRim:
            rim.sweepRest()
            // 转盘的活干完了，炉子转回正面，好放模具。
            turntable.faceFront()
        case .placeMold:
            powder = PowderBed(path: path, slotWidth: mold.slotWidth, outline: outline, thickness: MoldModel.thickness)
        case .pourPowder:
            powder?.beginLeveling()
        case .liftMold:
            // 线香递到炉子中间等着，别挡住起头的亮点。
            hand.point = [0.036, 0.050]
        default:
            break
        }
    }

    /// 手拿着匙：粉一直匀匀地往下撒，停着、走着都一样。匙是慢慢倾过去的，刚按下时只落一点点。
    private func sprinkle(from last: SIMD2<Float>, _ dt: Float) {
        guard spoonful > 0 else { return }
        spoonTilt = min(spoonTilt + dt / 0.3, 1)
        spoonful = max(spoonful - dt / tools.spoon.capacity, 0)
        powder?.pour(from: turntable.toAsh(last), to: turntable.toAsh(hand.point), amount: PowderBed.flow * spoonTilt * dt, radius: tools.spoon.spill)
        pouredTo = hand.point
    }

    func frame(_ dt: Float) {
        let angle = turntable.angle
        let turn = turntable.step(dt)
        if turn != 0, isToolDown, let step = working { spun(step, from: angle, turn: turn) }

        hand.speed += (travelled / max(dt, 0.001) - hand.speed) * min(dt * 12, 1)
        travelled = 0
        if let last = pouredTo { sprinkle(from: last, dt) }
        // 抬手的工夫，香匙在盒里又舀满了。
        if !hand.isDown { spoonful = min(spoonful + dt * 2.5, 1) }
        if isToolDown {
            effort = min(abs(turn) / max(dt, 0.001) / 4.5, 1)
        } else if hand.isDown, working != .pourPowder || spoonful > 0 {
            effort = min(hand.speed / 0.22, 1)
            if working == .pourPowder { effort = 0.5 }
        } else {
            effort = 0
        }
        if let step = settling, settle(step, force: min(dt * 9, 0.6)) { settling = nil }
        onFrame?(dt)
    }

    /// 返回是不是收拾完了。
    private func settle(_ step: Ritual.Step, force: Float) -> Bool {
        switch step {
        case .pressAsh: ash.pressRest(force: force)
        case .levelPowder: powder?.levelRest(force: force) ?? true
        default: true
        }
    }

    private func finishSettling() {
        while let step = settling { if settle(step, force: 0.6) { settling = nil } }
    }

    // MARK: - 自动

    /// 转着做的一步，整个做完大约要转多少（弧度）。
    private func spinNeeded(_ step: Ritual.Step) -> Float {
        2 * .pi * (step == .pressAsh ? tools.tamper.blade.turns : 1.05)
    }

    /// 快速打篆：把手放到这一步路线的 `t` 处（0...1）；靠转盘的步骤就让盘子自己转。
    /// - Parameter seconds: 这一步一共要演多久。
    func play(_ step: Ritual.Step, at t: Float, seconds: Float) {
        if Self.isSpun(step) {
            working = step
            isToolDown = true
            turntable.drive(speed: min(spinNeeded(step) / seconds, Turntable.fastest))
            return
        }
        let p: SIMD2<Float>
        switch step {
        case .loosenAsh: p = HandScript.stir(t)
        case .pourPowder: p = path.point(at: t); spoonful = 1
        case .levelPowder: p = HandScript.scrape(t, outline: outline)
        default: return
        }
        let q = turntable.toDesk(p)
        isPlaying = true
        if hand.isDown { move(step, to: q) } else { touchDown(step, at: q) }
        isPlaying = false
    }

    func takeAshChanges() -> FieldPatch? { ash.takeChanges() }
    func takePowderChanges() -> FieldPatch? { powder?.takeChanges() }

    #if DEBUG
    /// 调画面用：直接摆成做到 `step` 的 `t` 处的样子。
    func rehearse(_ step: Ritual.Step, to t: Float, look: SceneLook, isPressed: Bool) {
        use(look.tools)
        reset(mold: look.mold, isPressed: isPressed)
        for s in Ritual.Step.handmade {
            let end = s == step ? t : 1
            if Self.isSpun(s) {
                let step: Float = 0.05
                var angle: Float = 0
                while angle < spinNeeded(s) * end { spun(s, from: angle, turn: step); angle += step }
                working = s
                isToolDown = true
            } else if s.gesture == .work {
                for k in 0...Int(900 * end) { play(s, at: Float(k) / 900, seconds: 1) }
            }
            guard s != step else { break }
            liftHand()
            finish(s)
        }
        if step == .pourPowder { spoonful = 0.7 }
        if step == .lightIncense { touchDown(step, at: sealHead) }
    }
    #endif
}

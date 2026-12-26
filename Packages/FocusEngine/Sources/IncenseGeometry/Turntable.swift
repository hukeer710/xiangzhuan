import simd

/// 炉子底下的转盘：手拨一下，盘子带着炉子转，松手后凭惯性再滑一小段。
public struct Turntable: Sendable {
    /// 转了多少（弧度）。从上往下看，正数是逆时针。
    public private(set) var angle: Float = 0
    /// 每秒转多少弧度。
    public private(set) var speed: Float = 0
    /// 盘子有多沉（秒）。越沉，松手后滑得越久。
    public var glide: Float

    private var isHeld = false
    private var isHoming = false
    /// 手上攒着、还没转出去的角度。
    private var pending: Float = 0

    public static let fastest: Float = 9

    public init(glide: Float = 0.8) { self.glide = glide }

    /// 灰面上的一点，现在在桌上的哪里。
    public func toDesk(_ p: SIMD2<Float>) -> SIMD2<Float> { Self.rotate(p, angle) }
    /// 桌上的一点，对着灰面上的哪里。
    public func toAsh(_ p: SIMD2<Float>) -> SIMD2<Float> { Self.rotate(p, -angle) }

    /// 绕竖轴转（从 +z 转向 +x），和场景里实体的转法一致。
    private static func rotate(_ p: SIMD2<Float>, _ a: Float) -> SIMD2<Float> {
        SIMD2(p.x * cos(a) + p.y * sin(a), -p.x * sin(a) + p.y * cos(a))
    }

    // MARK: 手

    /// 手按住盘子：正在滑的也停下来。
    public mutating func grab() {
        isHeld = true
        isHoming = false
        speed = 0
        pending = 0
    }

    /// 手在桌面上从 `a` 移到 `b`，盘子跟着转。离盘心近时按一段固定的半径算，免得一碰就飞转。
    public mutating func drag(from a: SIMD2<Float>, to b: SIMD2<Float>) {
        guard isHeld else { return }
        let middle = (a + b) / 2, d = b - a
        // 桌上角度从 +x 转向 +z 是负方向。
        pending += (middle.y * d.x - middle.x * d.y) / max(simd_length_squared(middle), 0.05 * 0.05)
    }

    public mutating func release() { isHeld = false }

    /// 直接按给定的速度转，快速打篆用。
    public mutating func drive(speed: Float) {
        isHeld = false
        isHoming = false
        self.speed = speed
    }

    /// 慢慢转回正面，走近的一边。
    public mutating func faceFront() {
        isHeld = false
        isHoming = true
        speed = 0
    }

    public mutating func reset() { self = Turntable(glide: glide) }

    public var isFacingFront: Bool { abs(angle - (angle / (2 * .pi)).rounded() * 2 * .pi) < 0.0005 }

    /// 松手后还在自己滑，或者正转回正面。
    public var isGliding: Bool { !isHeld && (isHoming || speed != 0) }

    // MARK: 每帧

    /// 往前走一帧，返回这一帧转了多少。
    @discardableResult
    public mutating func step(_ dt: Float) -> Float {
        guard dt > 0 else { return 0 }
        var turn: Float
        if isHeld {
            turn = min(max(pending, -Self.fastest * dt), Self.fastest * dt)
            // 一帧转不完的留到下一帧，卡顿时盘子也不会比手少转一截；攒太多就算了，免得手停了盘子还在追。
            pending = min(max(pending - turn, -1), 1)
            // 记住最近的快慢，松手后接着滑。
            speed += (turn / dt - speed) * min(dt * 18, 1)
        } else if isHoming {
            let home = (angle / (2 * .pi)).rounded() * 2 * .pi
            turn = (home - angle) * (1 - exp(-dt * 5))
            if abs(home - angle - turn) < 0.0004 { turn = home - angle; isHoming = false }
        } else {
            // 工具一直压在灰上，轴承也有摩擦：转得慢了会稳稳停住，不会没完没了地飘。
            let slowed = abs(speed) * exp(-dt / glide) - 0.7 / glide * dt
            speed = slowed < 0.02 ? 0 : (speed < 0 ? -slowed : slowed)
            turn = speed * dt
        }
        angle += turn
        return turn
    }
}

import AppKit
import QuartzCore

/// 动态小眼睛：
/// - 两个白色小圆点组成的小眼睛，会眨眼（偶尔单眼眨）
/// - 目光会左右 / 上下看，偶尔转一圈
/// - 偶尔歪头转动
/// - 小圆点会平滑变成圆角长方形的眼睛（闭眼时也呈现圆角长条）
///
/// 使用两个 CALayer 绘制，30fps 定时器驱动，仅在“小眼睛”模式可见时运行。
final class EyesView: NSView {
    private let leftEye = CALayer()
    private let rightEye = CALayer()

    // 造型参数
    private let circleDiameter: CGFloat = 11.5
    private let rectWidth: CGFloat = 15.5
    private let rectHeight: CGFloat = 8.5
    private let rectCorner: CGFloat = 3.8
    private let eyeSpacing: CGFloat = 21

    // 动画状态
    private var timer: Timer?
    private var isAnimating = false
    private var lastTick: CFTimeInterval = 0
    private var now: Double = 0

    private var gaze = CGPoint.zero          // 当前目光偏移（x 正=右，y 正=下）
    private var gazeTarget = CGPoint.zero
    private var nextGazeChange: Double = 0.5

    private var blinkStart: Double?
    private var nextBlink: Double = 2.2
    private var winkSide = 0                 // 0=双眼，1=左眼，2=右眼

    private var morph: CGFloat = 0           // 0=圆点，1=圆角长方形
    private var morphTarget: CGFloat = 0
    private var nextMorphEvent: Double = 4.5

    private var tilt: CGFloat = 0            // 歪头角度（度）
    private var tiltTarget: CGFloat = 0
    private var nextTiltEvent: Double = 6.5

    private var rollStart: Double?
    private var nextRoll: Double = 9.0
    private var rollDirection: CGFloat = 1

    private var leftOpen: CGFloat = 1
    private var rightOpen: CGFloat = 1
    private var leftMorph: CGFloat = 0
    private var rightMorph: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for eye in [leftEye, rightEye] {
            eye.backgroundColor = NSColor(calibratedRed: 0.965, green: 0.965, blue: 0.975, alpha: 1).cgColor
            eye.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer?.addSublayer(eye)
        }
        applyPose()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        timer?.invalidate()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyPose()
    }

    // MARK: - 启停

    func setAnimating(_ animating: Bool) {
        guard animating != isAnimating else { return }
        isAnimating = animating
        if animating {
            lastTick = CACurrentMediaTime()
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        t.tolerance = 0.008
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - 动画主循环

    private func tick() {
        let current = CACurrentMediaTime()
        let dt = min(0.1, max(0, current - lastTick))
        lastTick = current
        now += dt

        // 1. 目光：随机看向左右 / 上 / 中间
        if now >= nextGazeChange {
            let targets: [(CGFloat, CGFloat)] = [
                (-4.6, 0), (4.6, 0), (0, 0), (0, 0),
                (-3.9, -1.2), (3.9, 1.2), (0, -1.4), (-3.9, 1.0), (3.9, -1.0)
            ]
            let pick = targets.randomElement() ?? (0, 0)
            gazeTarget = CGPoint(x: pick.0, y: pick.1)
            nextGazeChange = now + Double.random(in: 0.9...2.3)
        }

        // 2. 偶尔转一圈（目光沿小椭圆滚动）
        if now >= nextRoll, rollStart == nil {
            rollStart = now
            rollDirection = Bool.random() ? 1 : -1
            nextRoll = now + Double.random(in: 9...15)
        }
        var desiredGaze = gazeTarget
        if let start = rollStart {
            let progress = (now - start) / 1.15
            if progress >= 1 {
                rollStart = nil
            } else {
                let angle = CGFloat(progress) * 2 * .pi * rollDirection
                desiredGaze = CGPoint(x: cos(angle) * 4.6, y: sin(angle) * 1.9)
            }
        }
        let gazeEase = 1 - CGFloat(exp(-dt * 8))
        gaze.x += (desiredGaze.x - gaze.x) * gazeEase
        gaze.y += (desiredGaze.y - gaze.y) * gazeEase

        // 3. 眨眼：大部分是双眼眨，偶尔单眼眨（眨眼时小圆点压成圆角长条）
        if now >= nextBlink {
            blinkStart = now
            nextBlink = now + Double.random(in: 2.2...4.8)
            winkSide = Int.random(in: 0..<6) == 0 ? (Bool.random() ? 1 : 2) : 0
        }
        var close: CGFloat = 0
        if let start = blinkStart {
            let progress = (now - start) / 0.26
            if progress >= 1 {
                blinkStart = nil
            } else if progress < 0.32 {
                let q = CGFloat(progress / 0.32)
                close = q * q * (3 - 2 * q)
            } else {
                let q = CGFloat((progress - 0.32) / 0.68)
                close = 1 - q * q * (3 - 2 * q)
            }
        }
        let leftClose: CGFloat = (winkSide == 2) ? 0 : close
        let rightClose: CGFloat = (winkSide == 1) ? 0 : close

        // 4. 偶尔整体变成圆角长方形眼睛
        if now >= nextMorphEvent {
            morphTarget = morphTarget == 0 ? 1 : 0
            nextMorphEvent = now + (morphTarget == 1 ? Double.random(in: 1.3...2.1) : Double.random(in: 4.0...7.0))
        }
        let morphEase = 1 - CGFloat(exp(-dt * 9))
        morph += (morphTarget - morph) * morphEase

        // 5. 偶尔歪头转动
        if now >= nextTiltEvent {
            tiltTarget = tiltTarget == 0 ? (Bool.random() ? -10 : 10) : 0
            nextTiltEvent = now + (tiltTarget == 0 ? Double.random(in: 3.2...6.0) : Double.random(in: 0.8...1.3))
        }
        let tiltEase = 1 - CGFloat(exp(-dt * 10))
        tilt += (tiltTarget - tilt) * tiltEase

        // 合成每只眼睛的姿态
        leftOpen = 1 - 0.66 * leftClose
        rightOpen = 1 - 0.66 * rightClose
        leftMorph = max(morph, leftClose * 0.85)
        rightMorph = max(morph, rightClose * 0.85)

        applyPose()
    }

    // MARK: - 绘制

    private func applyPose() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let midX = bounds.width / 2
        let midY = bounds.height / 2 // 本视图未翻转，y 向上
        let rotation = tilt * .pi / 180

        updateEye(
            leftEye,
            center: CGPoint(x: midX - eyeSpacing / 2 + gaze.x, y: midY - gaze.y),
            openness: leftOpen,
            eyeMorph: leftMorph,
            rotation: rotation
        )
        updateEye(
            rightEye,
            center: CGPoint(x: midX + eyeSpacing / 2 + gaze.x, y: midY - gaze.y),
            openness: rightOpen,
            eyeMorph: rightMorph,
            rotation: rotation
        )
    }

    private func updateEye(_ eye: CALayer, center: CGPoint, openness: CGFloat, eyeMorph: CGFloat, rotation: CGFloat) {
        let m = max(0, min(1, eyeMorph))
        let width = circleDiameter + (rectWidth - circleDiameter) * m
        let baseHeight = circleDiameter + (rectHeight - circleDiameter) * m
        let height = max(1.2, baseHeight * max(0.05, openness))

        let circleCorner = min(width, height) / 2
        let rectCornerClamped = min(rectCorner, min(width, height) / 2)
        eye.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        eye.cornerRadius = circleCorner * (1 - m) + rectCornerClamped * m
        eye.position = center
        eye.setAffineTransform(CGAffineTransform(rotationAngle: rotation))
    }
}

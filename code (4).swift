import SwiftUI

enum FireMode: String, CaseIterable, Identifiable {
    case fullAuto = "FULL AUTO"
    case burst3 = "3-BURST"
    case semi = "SEMI-AUTO"

    var id: String { rawValue }
}

struct WeaponPreset: Identifiable {
    let id = UUID()
    let name: String
    let rpm: Double
    let magazineSize: Int
    let reloadTime: Double
    let recoilBase: Double

    static let defaults: [WeaponPreset] = [
        WeaponPreset(name: "M4A1", rpm: 800, magazineSize: 30, reloadTime: 2.0, recoilBase: 1.0),
        WeaponPreset(name: "AK-47", rpm: 600, magazineSize: 30, reloadTime: 2.5, recoilBase: 1.45),
        WeaponPreset(name: "MP5", rpm: 800, magazineSize: 30, reloadTime: 1.8, recoilBase: 0.75),
        WeaponPreset(name: "MG42", rpm: 1200, magazineSize: 100, reloadTime: 4.0, recoilBase: 1.6)
    ]
}

struct ShotImpact: Identifiable {
    let id = UUID()
    let normalizedX: CGFloat // -1.0 ... 1.0
    let normalizedY: CGFloat // -1.0 ... 1.0
    let age: Double
}

@MainActor
final class SimulatorEngine: ObservableObject {
    @Published var weaponName: String = "M4A1"
    @Published var rpm: Double = 800
    @Published var magazineSize: Int = 30
    @Published var reloadDuration: Double = 2.0
    @Published var recoilBase: Double = 1.0
    @Published var mode: FireMode = .fullAuto

    @Published var currentAmmo: Int = 30
    @Published var isReloading: Bool = false
    @Published var reloadProgress: Double = 0.0
    @Published var isTriggerHeld: Bool = false
    @Published var recoilHeat: Double = 0.0
    @Published var totalShots: Int = 0
    @Published var simElapsed: Double = 0.0
    @Published var impacts: [ShotImpact] = []
    @Published var statusText: String = "READY"

    private var cooldown: Double = 0.0
    private var reloadTimer: Double = 0.0
    private var burstRemaining: Int = 0
    private var semiReady: Bool = true

    var theoreticalRPS: Double {
        rpm / 60.0
    }

    var effectiveRPM: Double {
        guard simElapsed > 0.1 else { return 0.0 }
        return (Double(totalShots) / simElapsed) * 60.0
    }

    func applyPreset(_ preset: WeaponPreset) {
        weaponName = preset.name
        rpm = preset.rpm
        magazineSize = preset.magazineSize
        currentAmmo = preset.magazineSize
        reloadDuration = preset.reloadTime
        recoilBase = preset.recoilBase
        isReloading = false
        reloadProgress = 0.0
        reloadTimer = 0.0
        cooldown = 0.0
        burstRemaining = 0
        recoilHeat = 0.0
        impacts.removeAll()
        statusText = "LOADED \(preset.name)"
    }

    func setTrigger(_ pressed: Bool) {
        isTriggerHeld = pressed
        if pressed {
            if mode == .burst3 && burstRemaining == 0 && semiReady {
                burstRemaining = 3
                semiReady = false
            } else if mode == .semi && semiReady && cooldown <= 0 {
                fireSingleShot()
                semiReady = false
            }
            if !isReloading {
                statusText = "FIRING"
            }
        } else {
            semiReady = true
            if !isReloading {
                statusText = "READY"
            }
        }
    }

    func startReload() {
        guard !isReloading, currentAmmo < magazineSize else { return }
        isReloading = true
        reloadTimer = reloadDuration
        reloadProgress = 0.0
        burstRemaining = 0
        statusText = "RELOADING..."
    }

    func resetStats() {
        totalShots = 0
        simElapsed = 0.0
        recoilHeat = 0.0
        impacts.removeAll()
        currentAmmo = magazineSize
        isReloading = false
        reloadProgress = 0.0
        statusText = "RESET"
    }

    func step(dt: Double) {
        let clampedDT = min(dt, 0.05)
        simElapsed += clampedDT
        recoilHeat = max(0.0, recoilHeat - clampedDT * 1.8)

        // 着弾マーカーの寿命更新
        impacts = impacts.compactMap { item in
            let nextAge = item.age + clampedDT
            return nextAge < 3.0 ? ShotImpact(id: item.id, normalizedX: item.normalizedX, normalizedY: item.normalizedY, age: nextAge) : nil
        }

        if isReloading {
            reloadTimer -= clampedDT
            reloadProgress = min(1.0, max(0.0, 1.0 - (reloadTimer / max(0.05, reloadDuration))))
            if reloadTimer <= 0 {
                isReloading = false
                reloadTimer = 0
                reloadProgress = 0
                currentAmmo = magazineSize
                statusText = "RELOAD COMPLETE"
            }
            return
        }

        if cooldown > 0 {
            cooldown -= clampedDT
        }

        if isTriggerHeld && mode == .fullAuto && cooldown <= 0 {
            _ = fireSingleShot()
        }

        if burstRemaining > 0 && cooldown <= 0 {
            if fireSingleShot() {
                burstRemaining -= 1
            } else {
                burstRemaining = 0
            }
        }
    }

    @discardableResult
    private func fireSingleShot() -> Bool {
        if currentAmmo <= 0 {
            isReloading = true
            reloadTimer = reloadDuration
            reloadProgress = 0.0
            statusText = "AUTO RELOAD"
            return false
        }

        let interval = 60.0 / max(1.0, rpm)
        currentAmmo -= 1
        totalShots += 1
        cooldown += interval
        if cooldown < 0 { cooldown = 0 }

        let spread = CGFloat((0.08 + recoilHeat * 0.22) * recoilBase)
        let nx = max(-0.92, min(0.92, CGFloat.random(in: -1...1) * spread))
        let ny = max(-0.92, min(0.92, CGFloat.random(in: -1...1) * spread - CGFloat(recoilHeat * 0.08)))
        impacts.append(ShotImpact(normalizedX: nx, normalizedY: ny, age: 0))
        if impacts.count > 80 {
            impacts.removeFirst(impacts.count - 80)
        }

        recoilHeat = min(3.5, recoilHeat + 0.28 * recoilBase)
        statusText = "BANG! #\(totalShots)"

        if currentAmmo == 0 {
            isReloading = true
            reloadTimer = reloadDuration
            reloadProgress = 0.0
            statusText = "MAG EMPTY -> RELOAD"
        }
        return true
    }
}

struct ContentView: View {
    @StateObject private var sim = SimulatorEngine()
    @State private var lastDate = Date()

    var body: some View {
        TimelineView(.animation) { context in
            mainLayout
                .onChange(of: context.date) { newDate in
                    let dt = newDate.timeIntervalSince(lastDate)
                    lastDate = newDate
                    sim.step(dt: dt)
                }
        }
        .padding()
        .background(Color.black.opacity(0.92))
        .foregroundStyle(.white)
    }

    private var mainLayout: some View {
        VStack(spacing: 16) {
            // ヘッダー
            HStack {
                Label("TACTICAL ROF SIMULATOR", systemImage: "scope")
                    .font(.headline.monospaced())
                    .foregroundStyle(.green)
                Spacer()
                Text(sim.statusText)
                    .font(.caption.monospaced().bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.green.opacity(0.18))
                    .clipShape(Capsule())
            }

            HStack(alignment: .top, spacing: 16) {
                // 左パネル: プリセット＆パラメータ
                VStack(alignment: .leading, spacing: 12) {
                    Text("PRESETS")
                        .font(.caption.monospaced().bold())
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(WeaponPreset.defaults) { preset in
                            Button(preset.name) {
                                sim.applyPreset(preset)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(sim.weaponName == preset.name ? .green : .gray.opacity(0.35))
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        Text("RPM: \(Int(sim.rpm))")
                            .font(.subheadline.monospaced())
                        Slider(value: $sim.rpm, in: 120...1800, step: 10)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("MAGAZINE: \(sim.magazineSize)")
                            .font(.subheadline.monospaced())
                        Slider(value: Binding(
                            get: { Double(sim.magazineSize) },
                            set: {
                                sim.magazineSize = Int($0)
                                sim.currentAmmo = min(sim.currentAmmo, sim.magazineSize)
                            }
                        ), in: 5...150, step: 5)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "RELOAD TIME: %.1fs", sim.reloadDuration))
                            .font(.subheadline.monospaced())
                        Slider(value: $sim.reloadDuration, in: 0.5...5.0, step: 0.1)
                    }

                    Picker("MODE", selection: $sim.mode) {
                        ForEach(FireMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .frame(width: 250)
                .padding()
                .background(.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // 中央パネル: ターゲット集弾＆トリガー操作
                VStack(spacing: 14) {
                    Canvas { ctx, size in
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                        let radius = min(size.width, size.height) * 0.42

                        for ring in [1.0, 0.7, 0.4, 0.15] {
                            let r = radius * ring
                            let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                            ctx.stroke(Path(ellipseIn: rect), with: .color(.green.opacity(0.35)), lineWidth: 1)
                        }

                        // 十字線
                        var cross = Path()
                        cross.move(to: CGPoint(x: center.x - radius, y: center.y))
                        cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                        cross.move(to: CGPoint(x: center.x, y: center.y - radius))
                        cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                        ctx.stroke(cross, with: .color(.green.opacity(0.25)), lineWidth: 1)

                        // 着弾点
                        for impact in sim.impacts {
                            let px = center.x + impact.normalizedX * radius
                            let py = center.y + impact.normalizedY * radius
                            let alpha = max(0.1, 1.0 - (impact.age / 3.0))
                            let dot = CGRect(x: px - 3.5, y: py - 3.5, width: 7, height: 7)
                            ctx.fill(Path(ellipseIn: dot), with: .color(.yellow.opacity(alpha)))
                        }
                    }
                    .frame(height: 240)
                    .background(.black.opacity(0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    // 弾薬・リロードゲージ
                    VStack(spacing: 6) {
                        HStack {
                            Text(sim.isReloading ? "RELOADING" : "AMMO")
                                .font(.caption.monospaced().bold())
                            Spacer()
                            Text(sim.isReloading
                                 ? String(format: "%.0f%%", sim.reloadProgress * 100)
                                 : "\(sim.currentAmmo) / \(sim.magazineSize)")
                                .font(.subheadline.monospaced().bold())
                        }
                        ProgressView(
                            value: sim.isReloading
                                ? sim.reloadProgress
                                : Double(sim.currentAmmo) / Double(max(1, sim.magazineSize))
                        )
                        .tint(sim.isReloading ? .orange : .green)
                    }

                    // トリガー・リロードボタン
                    HStack(spacing: 12) {
                        Text(sim.isTriggerHeld ? "TRIGGER HELD" : "HOLD TO FIRE")
                            .font(.headline.monospaced().bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(sim.isTriggerHeld ? Color.red : Color.green.opacity(0.8))
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { _ in sim.setTrigger(true) }
                                    .onEnded { _ in sim.setTrigger(false) }
                            )

                        Button("RELOAD") {
                            sim.startReload()
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)

                        Button("RESET") {
                            sim.resetStats()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                // 右パネル: リアルタイム統計
                VStack(alignment: .leading, spacing: 12) {
                    Text("TELEMETRY")
                        .font(.caption.monospaced().bold())
                        .foregroundStyle(.secondary)

                    metricRow(title: "THEORETICAL RPS", value: String(format: "%.2f", sim.theoreticalRPS))
                    metricRow(title: "EFFECTIVE RPM", value: String(format: "%.1f", sim.effectiveRPM))
                    metricRow(title: "TOTAL SHOTS", value: "\(sim.totalShots)")
                    metricRow(title: "RECOIL HEAT", value: String(format: "%.2f", sim.recoilHeat))
                    metricRow(title: "ELAPSED", value: String(format: "%.1fs", sim.simElapsed))
                }
                .frame(width: 190)
                .padding()
                .background(.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func metricRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.monospaced().bold())
                .foregroundStyle(.green)
        }
    }
}

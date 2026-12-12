import AVFoundation

struct EQPreset: Identifiable, Hashable {
    let name: String
    let gains: [Float]
    var id: String { name }

    static let all: [EQPreset] = [
        .init(name: "Выкл.", gains: Array(repeating: 0, count: 10)),
        .init(name: "Усиление басов", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        .init(name: "Ослабление басов", gains: [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
        .init(name: "Усиление высоких", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        .init(name: "Вокал", gains: [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
        .init(name: "Рок", gains: [5, 4, 2, -1, -2, -1, 2, 4, 5, 5]),
        .init(name: "Поп", gains: [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]),
        .init(name: "Электроника", gains: [5, 4, 1, 0, -2, 2, 1, 2, 4, 5]),
        .init(name: "Хип-хоп", gains: [5, 4, 1, 3, -1, -1, 1, -1, 2, 3]),
        .init(name: "Классика", gains: [4, 3, 3, 2, -1, -1, 0, 2, 3, 4]),
        .init(name: "Джаз", gains: [3, 2, 1, 2, -2, -2, 0, 1, 2, 3]),
        .init(name: "Акустика", gains: [4, 4, 3, 1, 2, 1, 2, 3, 3, 2]),
        .init(name: "Громкость (Loudness)", gains: [6, 4, 0, 0, -2, 0, -1, -5, 5, 1]),
    ]
}

/// 10-band parametric equalizer + preamp, applied inside the audio engine.
final class Equalizer: ObservableObject {
    static let shared = Equalizer()
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    let unit = AVAudioUnitEQ(numberOfBands: 10)

    @Published var enabled: Bool { didSet { apply(); save() } }
    @Published var gains: [Float] { didSet { apply(); save() } }
    @Published var preamp: Float { didSet { apply(); save() } }

    var currentPreset: EQPreset? { EQPreset.all.first { $0.gains == gains } }

    init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: "eq.enabled") as? Bool ?? false
        gains = (d.array(forKey: "eq.gains") as? [Float]).flatMap { $0.count == 10 ? $0 : nil } ?? Array(repeating: 0, count: 10)
        preamp = d.object(forKey: "eq.preamp") as? Float ?? 0
        for (i, band) in unit.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = Self.frequencies[i]
            band.bandwidth = 1.0
        }
        apply()
    }

    func select(_ p: EQPreset) {
        gains = p.gains
        if p.gains.allSatisfy({ $0 == 0 }) { preamp = 0 }
    }

    func reset() { gains = Array(repeating: 0, count: 10); preamp = 0 }

    private func apply() {
        unit.bypass = !enabled
        unit.globalGain = preamp
        for (i, band) in unit.bands.enumerated() {
            band.gain = gains[i]
            band.bypass = false
        }
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(enabled, forKey: "eq.enabled")
        d.set(gains, forKey: "eq.gains")
        d.set(preamp, forKey: "eq.preamp")
    }
}

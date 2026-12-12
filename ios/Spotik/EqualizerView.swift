import SwiftUI

struct EqualizerView: View {
    @ObservedObject private var eq = Equalizer.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Toggle("Эквалайзер", isOn: $eq.enabled).tint(Theme.green).font(.headline)

                Menu {
                    ForEach(EQPreset.all) { p in
                        Button { eq.select(p); eq.enabled = !p.gains.allSatisfy { $0 == 0 } || eq.enabled } label: {
                            if eq.currentPreset == p { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                        }
                    }
                } label: {
                    HStack {
                        Text("Пресет"); Spacer()
                        Text(eq.currentPreset?.name ?? "Свой").foregroundStyle(Theme.sub)
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.sub)
                    }
                    .padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }.foregroundStyle(.white)

                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        VStack(spacing: 8) {
                            Text(String(format: "%+.0f", eq.gains[i])).font(.caption2.monospacedDigit()).foregroundStyle(Theme.sub)
                            VerticalGain(value: Binding(get: { eq.gains[i] }, set: { eq.gains[i] = $0 }))
                                .frame(height: 200)
                            Text(Equalizer.labels[i]).font(.caption2).foregroundStyle(Theme.sub)
                        }.frame(maxWidth: .infinity)
                    }
                }
                .opacity(eq.enabled ? 1 : 0.4).disabled(!eq.enabled)

                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("Предусиление"); Spacer(); Text(String(format: "%+.1f дБ", eq.preamp)).foregroundStyle(Theme.sub) }
                    Slider(value: $eq.preamp, in: -12...12, step: 0.5).tint(Theme.green)
                    Text("Если звук хрипит при усилении басов, уменьшите предусиление.")
                        .font(.caption).foregroundStyle(Theme.sub)
                }
                .padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                .opacity(eq.enabled ? 1 : 0.4).disabled(!eq.enabled)

                Button("Сбросить", role: .destructive) { eq.reset() }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Эквалайзер")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Vertical −12…+12 dB slider.
struct VerticalGain: View {
    @Binding var value: Float
    private let range: Float = 12

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let y = h * CGFloat((range - value) / (2 * range))
            ZStack {
                Capsule().fill(.white.opacity(0.2)).frame(width: 4)
                Rectangle().fill(.white.opacity(0.35)).frame(width: 10, height: 1).position(x: geo.size.width / 2, y: h / 2)
                Circle().fill(Theme.green).frame(width: 22, height: 22).position(x: geo.size.width / 2, y: y)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = Float(min(max(g.location.y / h, 0), 1))
                let v = ((range - f * 2 * range) * 2).rounded() / 2  // 0.5 dB steps
                if abs(v) < 0.4 { value = 0 } else { value = v }
            })
        }
        .frame(width: 30)
    }
}

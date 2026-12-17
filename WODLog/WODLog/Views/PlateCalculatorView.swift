import SwiftUI

struct PlateCalculatorView: View {
    /// Target in the user's display unit.
    @State var target: Double

    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @AppStorage("barWeightLb") private var barLb: Double = 45
    @AppStorage("barWeightKg") private var barKg: Double = 20

    private var bar: Double { unit == .lb ? barLb : barKg }
    private var barOptions: [Double] { unit == .lb ? [45, 35, 15] : [20, 15, 10] }
    private var plates: [Double] { unit == .lb ? [45, 35, 25, 15, 10, 5, 2.5] : [25, 20, 15, 10, 5, 2.5, 1.25] }

    /// Greedy plate selection for one side.
    private var perSide: [Double] {
        var remaining = max(0, (target - bar) / 2)
        var result: [Double] = []
        for p in plates {
            while remaining + 0.0001 >= p {
                result.append(p)
                remaining -= p
            }
        }
        return result
    }

    private var loaded: Double { bar + perSide.reduce(0, +) * 2 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Target")
                        TextField("0", value: $target, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.title3.bold())
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                    Picker("Bar", selection: unit == .lb ? $barLb : $barKg) {
                        ForEach(barOptions, id: \.self) { Text("\(fmt($0)) \(unit.rawValue)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    BarbellDiagram(plates: perSide, unit: unit)
                        .frame(height: 150)
                        .listRowInsets(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))

                    if target < bar {
                        Text("That's less than the bar (\(fmt(bar)) \(unit.rawValue)).")
                            .foregroundStyle(.secondary)
                    } else if perSide.isEmpty {
                        Text("Just the bar.")
                    } else {
                        HStack {
                            Text("Each side")
                            Spacer()
                            Text(perSide.map(fmt).joined(separator: " + ")).bold()
                        }
                    }
                    if abs(loaded - target) > 0.01, target >= bar {
                        Text("Closest you can load: \(fmt(loaded)) \(unit.rawValue)")
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Load the bar")
                }

                Section("Quick adjust") {
                    HStack {
                        ForEach(unit == .lb ? [-10.0, -5, 5, 10] : [-5.0, -2.5, 2.5, 5], id: \.self) { d in
                            Button((d > 0 ? "+" : "") + fmt(d)) { target = max(0, target + d) }
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle("Plate Calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%g", v)
    }
}

/// Simple side view of one end of the barbell.
struct BarbellDiagram: View {
    let plates: [Double]
    let unit: WeightUnit

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            HStack(spacing: 2) {
                Rectangle().fill(Color.gray.opacity(0.6)).frame(width: 40, height: 10)   // sleeve start
                Rectangle().fill(Color.gray).frame(width: 8, height: 26)                 // collar
                ForEach(Array(plates.enumerated()), id: \.offset) { _, p in
                    let style = Self.style(p, unit: unit)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(style.color)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.25)))
                        .frame(width: style.width, height: h * style.heightRatio)
                        .overlay(
                            Text(p == p.rounded() ? String(Int(p)) : String(format: "%g", p))
                                .font(.system(size: 9, weight: .bold))
                                .rotationEffect(.degrees(-90))
                                .fixedSize()
                                .foregroundStyle(style.color == .white || style.color == .yellow ? Color.black : Color.white)
                        )
                }
                Rectangle().fill(Color.gray.opacity(0.6)).frame(height: 10)              // rest of sleeve
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    static func style(_ p: Double, unit: WeightUnit) -> (color: Color, width: CGFloat, heightRatio: CGFloat) {
        // Approximate competition bumper colors.
        let kg = unit == .kg ? p : p * WeightUnit.kgPerLb
        switch kg {
        case 22...: return (.red, 22, 1.0)          // 25 kg
        case 18..<22: return (.blue, 20, 1.0)       // 20 kg / 45 lb
        case 14..<18: return (.yellow, 18, 1.0)     // 15 kg / 35 lb
        case 9..<14: return (.green, 16, 1.0)       // 10 kg / 25 lb
        case 6..<9: return (.black, 14, 0.75)       // 15 lb
        case 4..<6: return (.white, 12, 0.6)        // 5 kg / 10 lb
        default: return (.gray, 9, 0.45)            // change plates
        }
    }
}

/// Wrapper so a weight can drive `.sheet(item:)`.
struct PlateTarget: Identifiable {
    let id = UUID()
    let weight: Double   // display unit
}

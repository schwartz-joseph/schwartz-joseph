import SwiftUI

/// Reverse plate calculator: tap the plates on one side of the bar, get the total.
struct PlateCounterView: View {
    /// When set, shows a "Use" button that hands back the total (display unit).
    var onUse: ((Double) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var unit: WeightUnit = .lb
    @AppStorage("barWeightLb") private var barLb: Double = 45
    @AppStorage("barWeightKg") private var barKg: Double = 20
    @State private var plates: [Double] = []   // one side, inside to outside

    private var bar: Double { unit == .lb ? barLb : barKg }
    private var barOptions: [Double] { unit == .lb ? [45, 35, 15] : [20, 15, 10] }
    private var plateSizes: [Double] { unit == .lb ? [45, 35, 25, 15, 10, 5, 2.5] : [25, 20, 15, 10, 5, 2.5, 1.25] }
    private var total: Double { bar + plates.reduce(0, +) * 2 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 4) {
                        Text("\(fmt(total)) \(unit.rawValue)")
                            .font(.system(size: 52, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(unit == .lb ? "≈ \(fmt((total * WeightUnit.kgPerLb * 10).rounded() / 10)) kg"
                                         : "≈ \(fmt((total / WeightUnit.kgPerLb).rounded())) lb")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)

                    BarbellDiagram(plates: plates, unit: unit)
                        .frame(height: 130)
                        .listRowInsets(EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))

                    Picker("Bar", selection: unit == .lb ? $barLb : $barKg) {
                        ForEach(barOptions, id: \.self) { Text("\(fmt($0)) \(unit.rawValue) bar").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(plateSizes, id: \.self) { p in
                            let style = BarbellDiagram.style(p, unit: unit)
                            Button {
                                withAnimation { plates.append(p) }
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            } label: {
                                Text(fmt(p))
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 54)
                                    .background(style.color, in: Circle())
                                    .overlay(Circle().stroke(Color.black.opacity(0.2)))
                                    .foregroundStyle(style.color == .white || style.color == .yellow || style.color == .gray ? Color.black : Color.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Tap the plates on one side")
                } footer: {
                    Text("Both sides are counted. Plates are listed inside to outside.")
                }

                if !plates.isEmpty {
                    Section("Each side") {
                        HStack {
                            Text(plates.map(fmt).joined(separator: " + "))
                            Spacer()
                            Button("Undo", systemImage: "arrow.uturn.backward") {
                                withAnimation { _ = plates.popLast() }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                        Button("Clear bar", role: .destructive) {
                            withAnimation { plates.removeAll() }
                        }
                    }
                }
            }
            .navigationTitle("Plate Counter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(onUse == nil ? "Done" : "Cancel") { dismiss() }
                }
                if let onUse {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use \(fmt(total))") {
                            onUse(total)
                            dismiss()
                        }
                        .bold()
                    }
                }
            }
        }
    }

    private func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%g", v)
    }
}

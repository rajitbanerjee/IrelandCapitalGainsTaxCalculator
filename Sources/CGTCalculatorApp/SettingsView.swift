import SwiftUI
import AppKit
import CGTEngine

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false
    @AppStorage("textSize") private var textSize: TextSize = .large

    var body: some View {
        let s = model.data.settings
        Form {
            Section("Appearance") {
                Picker("Text size", selection: $textSize) {
                    ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Zoom with ⌘+ and ⌘−. ⌘0 returns to the default size.")
                    .appFont(.callout).foregroundStyle(.secondary)
            }
            Section("Tax rules") {
                TextField("Annual exemption (€)", value: Binding(
                    get: { s.annualExemption },
                    set: { var n = s; n.annualExemption = max(0, $0); model.updateSettings(n) }), format: .number)
                Picker("Losses & exemption across rates", selection: Binding(
                    get: { s.lossAllocation },
                    set: { var n = s; n.lossAllocation = $0; model.updateSettings(n) })) {
                    ForEach(LossAllocation.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section("CGT rates (by disposal date, Irish time)") {
                ForEach(s.rates.sorted { $0.fromDay < $1.fromDay }) { r in
                    HStack {
                        Text("From \(r.fromDay)")
                        Spacer()
                        TextField("Rate %", value: Binding(
                            get: { r.rate * 100 },
                            set: { v in
                                var n = s
                                if let i = n.rates.firstIndex(where: { $0.id == r.id }) { n.rates[i].rate = v / 100 }
                                model.updateSettings(n)
                            }), format: .number)
                        .frame(width: 60)
                        Text("%")
                        Button(role: .destructive) {
                            var n = s; n.rates.removeAll { $0.id == r.id }; model.updateSettings(n)
                        } label: { Image(systemName: "minus.circle").frame(width: 22, height: 22).contentShape(Rectangle()) }
                        .accessibilityLabel("Remove rate from \(r.fromDay)")
                        .buttonStyle(.borderless).disabled(s.rates.count <= 1)
                    }
                }
                AddRateRow { day, rate in
                    var n = s; n.rates.append(RateChange(fromDay: day, rate: rate)); model.updateSettings(n)
                }
            }
            Section {
                LabeledContent("Data folder") {
                    Text(model.dataDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                }
                HStack {
                    Button("Choose Folder…") { model.chooseDataFolder() }
                    Button("Show in Finder") { model.revealDataFolder() }
                    Button("Restore from Backup…") { model.showRestore = true; NSApp.windows.first { $0.canBecomeMain && $0.isVisible && $0.title != "Settings" }?.makeKeyAndOrderFront(nil) }
                    if DataStore.customDirectory != nil {
                        Button("Use Default Location") { model.useDefaultDataFolder() }
                    }
                }
            } header: {
                Text("Data")
            } footer: {
                Text("Pick a folder your cloud drive syncs (e.g. Documents/CGT with Google Drive) to keep your data safe if the app or Mac is replaced. On a new Mac, choose the same folder and pick Open Existing Data. Backups are kept in its Backups subfolder. Avoid using the app on two Macs at the same time.")
                    .appFont(.callout).foregroundStyle(.secondary)
            }
            Section("Tax rules and data") {
                HStack {
                    Button("Restore Default Tax Rules") { model.updateSettings(.irishDefault) }
                    Spacer()
                    Button("Clear All Data…", role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .confirmationDialog("Clear all transactions, payments and settings?", isPresented: $confirmReset) {
            Button("Clear All Data", role: .destructive) { model.resetAll() }
        } message: {
            Text("A backup of the current data file is saved to the Backups folder first.")
        }
    }
}

struct AddRateRow: View {
    let add: (String, Double) -> Void
    @State private var date = Date()
    @State private var rate: Double?
    var body: some View {
        HStack {
            Text("New rate from")
            ISODatePicker(label: "New rate start date", date: $date)
            TextField("Rate %", value: $rate, format: .number).frame(width: 60)
            Text("%")
            Button("Add") {
                if let r = rate, r > 0, r < 100 { add(IrishDates.day(date), r / 100); rate = nil }
            }.disabled((rate ?? 0) <= 0)
        }
    }
}

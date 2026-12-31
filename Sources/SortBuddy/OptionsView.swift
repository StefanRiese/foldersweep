import SortCore
import SwiftUI

struct OptionsView: View {
    @Binding var settings: SortCore.Settings
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Folders", selection: $settings.arrangement) {
                Text("Kind").tag(SortCore.Settings.Arrangement.kind)
                Text("Kind / Year").tag(SortCore.Settings.Arrangement.kindAndYear)
                Text("Kind / Month").tag(SortCore.Settings.Arrangement.kindAndMonth)
            }
            Picker("Leave files newer than", selection: $settings.minAgeDays) {
                Text("Off").tag(0)
                Text("1 day").tag(1)
                Text("1 week").tag(7)
                Text("30 days").tag(30)
            }
            Toggle("Color folders in Finder", isOn: $settings.colorsFolders)
                .help("Colors the folders that files are sorted into. Folders with a color or tag of your own keep it.")
            Toggle("Collect duplicates in one folder", isOn: $settings.collectsDuplicates)
                .help("Files with exactly the same content go to the folder Duplikate. Nothing is deleted.")
            Toggle("Sort by topic", isOn: $settings.readsFiles)
            Text("Reads documents, scans and pictures. Nothing leaves this Mac.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Rules").font(.headline)
            Text("If the name or content of a file contains the text, it goes to the folder. The first match wins.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach($settings.rules) { $rule in
                        HStack {
                            TextField("Text", text: $rule.text, prompt: Text(verbatim: "Rechnung"))
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            TextField("Folder", text: $rule.folder, prompt: Text(verbatim: "Finanzen/Rechnungen"))
                            Button("Remove", systemImage: "minus.circle") {
                                let id = rule.id
                                settings.rules.removeAll { $0.id == id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(maxHeight: 220)
            Button("Add Rule", systemImage: "plus") { settings.rules.append(Rule(text: "", folder: "")) }
            Divider()
            SchedulePicker(updater: updater)
        }
        .padding(16)
        .frame(width: 420)
    }
}

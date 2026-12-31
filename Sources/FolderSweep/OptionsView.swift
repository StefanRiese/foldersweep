import FolderCore
import SwiftUI

struct OptionsView: View {
    @Binding var settings: FolderCore.Settings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Folders", selection: $settings.arrangement) {
                Text("Kind").tag(FolderCore.Settings.Arrangement.kind)
                Text("Kind / Year").tag(FolderCore.Settings.Arrangement.kindAndYear)
                Text("Kind / Month").tag(FolderCore.Settings.Arrangement.kindAndMonth)
            }
            Picker("Leave files newer than", selection: $settings.minAgeDays) {
                Text("Off").tag(0)
                Text("1 day").tag(1)
                Text("1 week").tag(7)
                Text("30 days").tag(30)
            }
            Toggle("Sort PDFs by topic", isOn: $settings.readsPDFs)
            Text("Reads the first pages, also of scans. Nothing leaves this Mac.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Rules").font(.headline)
            Text("If a name contains the text, the file goes to the folder. The first match wins.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach($settings.rules) { $rule in
                        HStack {
                            TextField("Name contains", text: $rule.text, prompt: Text(verbatim: "Rechnung"))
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
        }
        .padding(16)
        .frame(width: 420)
    }
}

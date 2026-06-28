import SwiftUI

struct CreateVMSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedOS = "Ubuntu"

    let onSave: (String, String) -> Void

    private let availableOS = ["Ubuntu", "Debian", "Alpine"]

    var body: some View {
        NavigationStack {
            Form {
                Section("VM Name") {
                    TextField("My VM", text: $name)
                }
                Section("Operating System") {
                    Picker("OS", selection: $selectedOS) {
                        ForEach(availableOS, id: \.self) { os in
                            Text(os).tag(os)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .navigationTitle("New VM")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Unnamed" : name
                        onSave(finalName, selectedOS)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

import SiftKit
import SwiftUI

/// The templates in Settings, and the sheet that edits one.
struct TemplatesSection: View {
    let library: LibraryModel
    @State private var editing: Draft?

    var body: some View {
        Section {
            ForEach(library.templates, id: \.name) { template in
                LabeledContent(template.name) {
                    Button("Edit…") { editing = Draft(template) }
                        .accessibilityLabel("Edit \(template.name)")
                }
            }
            Button("Add Template…") { editing = Draft(nil) }
        } header: {
            Text("Templates")
            Text("Sift follows the one that fits each call. If none does, you get Sift's usual notes.")
        }
        .onAppear(perform: library.loadTemplates)
        .sheet(item: $editing) { TemplateEditor(draft: $0, library: library) }
    }

    struct Draft: Identifiable {
        let id = UUID()
        let original: String?
        var name: String
        var instructions: String

        init(_ template: Template?) {
            original = template?.name
            name = template?.name ?? ""
            instructions = template?.instructions ?? ""
        }
    }
}

private struct TemplateEditor: View {
    @State var draft: TemplatesSection.Draft
    let library: LibraryModel
    @State private var problem: String?
    @State private var isConfirmingDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.original == nil ? "New Template" : "Edit Template").font(.brand(.headline))
            TextField("Name, such as Board meeting", text: $draft.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Name")
            VStack(alignment: .leading, spacing: 6) {
                Text("Say when to use it and what to add, as you would to a colleague.")
                    .font(.brand(.callout)).foregroundStyle(.secondary)
                TextEditor(text: $draft.instructions)
                    .font(.brand(.body))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
                    .frame(height: 170)
                    .accessibilityLabel("Instructions")
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.brand(.callout))
            }
            HStack {
                if let original = draft.original {
                    Button("Delete…", role: .destructive) { isConfirmingDelete = true }
                        .confirmationDialog(
                            "Delete the “\(original)” template?", isPresented: $isConfirmingDelete
                        ) {
                            Button("Delete", role: .destructive) {
                                finish { try library.deleteTemplate(original) }
                            }
                        } message: {
                            Text("Notes already written with it stay as they are.")
                        }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Save") {
                    finish {
                        try library.saveTemplate(
                            Template(name: draft.name, instructions: draft.instructions),
                            replacing: draft.original)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.name.isBlank || draft.instructions.isBlank)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func finish(_ change: () throws -> Void) {
        do {
            try change()
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

extension String {
    fileprivate var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

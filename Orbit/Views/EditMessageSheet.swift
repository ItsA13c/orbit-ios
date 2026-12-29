import SwiftUI
import PhotosUI

struct EditMessageSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    let message: ChatMessage

    @State private var text = ""
    @State private var attachments: [ImageAttachment] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isUploading = false
    @State private var isSaving = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Editing this message removes later replies and regenerates a fresh response.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .padding(.horizontal, 4)

                    if !attachments.isEmpty || store.selectedModelAllowsImages {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Attachments")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                                Spacer()
                                if store.selectedModelAllowsImages {
                                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 4, matching: .images) {
                                        HStack(spacing: 4) {
                                            if isUploading {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: "plus")
                                                    .font(.system(size: 11.5, weight: .bold))
                                            }
                                            Text("Add image")
                                                .font(.system(size: 12.5, weight: .semibold))
                                        }
                                        .foregroundStyle(OrbitColors.accent)
                                    }
                                    .disabled(isUploading)
                                }
                            }
                            .padding(.horizontal, 4)

                            if !attachments.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(attachments) { att in
                                            ZStack(alignment: .topTrailing) {
                                                AuthenticatedImageView(attachment: att, width: 76, height: 76, cornerRadius: 12)
                                                Button {
                                                    attachments.removeAll { $0.id == att.id }
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .font(.system(size: 18))
                                                        .foregroundStyle(.white, Color.black.opacity(0.75))
                                                }
                                                .buttonStyle(.plain)
                                                .offset(x: 5, y: -5)
                                            }
                                        }
                                    }
                                    .padding(.top, 4)
                                    .padding(.horizontal, 2)
                                }
                            }
                        }
                    }

                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden)
                        .font(.system(size: 15))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .frame(minHeight: 160)
                        .padding(12)
                        .orbitCard(cornerRadius: 16)

                    if let errorMsg {
                        Text(errorMsg)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitColors.red)
                            .padding(.horizontal, 4)
                    }

                    Button {
                        Task { await saveEdit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(scheme == .dark ? .black : .white)
                            }
                            Text(isSaving ? "Saving…" : "Save & regenerate")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            Capsule().fill(
                                canSave
                                    ? (scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08))
                                    : OrbitColors.tertiaryText(scheme).opacity(0.4)
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave || isSaving || isUploading)
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Edit message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                text = message.content
                attachments = message.attachments ?? []
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    isUploading = true
                    defer {
                        isUploading = false
                        pickerItems.removeAll()
                    }
                    for item in items {
                        do {
                            if let data = try await item.loadTransferable(type: Data.self) {
                                let att = try await store.uploadImageData(data)
                                attachments.append(att)
                            } else {
                                errorMsg = "Couldn't load the selected photo. Please try another image."
                            }
                        } catch {
                            errorMsg = error.localizedDescription
                        }
                    }
                }
            }
        }
    }

    private var canSave: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    private func saveEdit() async {
        isSaving = true
        errorMsg = nil
        defer { isSaving = false }
        do {
            try await store.editMessage(messageId: message.id, content: text, attachments: attachments)
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

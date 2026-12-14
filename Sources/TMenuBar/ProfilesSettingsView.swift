import MenuBarCore
import SwiftUI

struct ProfilesSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var editor: Editor?
    @State private var draftName = ""
    @State private var removal: GroupProfile?
    @State private var confirmingRemoval = false

    private enum Editor {
        case create(copy: Bool)
        case rename(UUID)

        var title: String {
            switch self {
            case .create: "Новый профиль"
            case .rename: "Переименовать профиль"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                profilesSection
                displaySection
                if let message = model.message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile-message")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .accessibilityIdentifier("profiles-settings")
        .alert(editor?.title ?? "Профиль", isPresented: editorPresented, presenting: editor) { editing in
            TextField("Название", text: $draftName)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") {
                switch editing {
                case .create(let copy): _ = model.createProfile(name: draftName, copyCurrent: copy)
                case .rename(let id): _ = model.renameProfile(id: id, name: draftName)
                }
            }
            .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Удалить профиль?", isPresented: $confirmingRemoval, presenting: removal) { profile in
            Button("Удалить", role: .destructive) { model.removeProfile(id: profile.id) }
        } message: { profile in
            Text("Профиль «\(profile.name)» и его привязки к дисплеям будут удалены.")
        }
    }

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Состав групп")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Menu {
                    Button("Копировать активную группу", systemImage: "plus.square.on.square") {
                        draftName = ""
                        editor = .create(copy: true)
                    }
                    Button("Начать с пустой группы", systemImage: "square") {
                        draftName = ""
                        editor = .create(copy: false)
                    }
                } label: {
                    Label("Создать", systemImage: "plus")
                }
                .fixedSize()
                .disabled(!model.canEditSelection)
            }

            VStack(spacing: 0) {
                ForEach(model.profiles.profiles) { profile in
                    if profile.id != model.profiles.profiles.first?.id {
                        Divider().padding(.horizontal, 12)
                    }
                    profileRow(profile)
                }
            }
            .profileSettingsPanel()

            Text("Галочки в разделе «Приложения» сохраняются в активный профиль. Если группа свёрнута, смена профиля сразу меняет видимость.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func profileRow(_ profile: GroupProfile) -> some View {
        let active = profile.id == model.activeProfileID
        return HStack(spacing: 8) {
            Button {
                model.useProfile(id: profile.id)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? InterfaceStyle.accent : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.name)
                            .font(.callout.weight(active ? .semibold : .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if active {
                            Text("Активный профиль")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 6)
                    Text(profile.selection.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel("Количество приложений — \(profile.selection.count)")
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(profile.name)
            .disabled(!model.canEditSelection)

            Menu {
                Button("Переименовать", systemImage: "pencil") {
                    draftName = profile.name
                    editor = .rename(profile.id)
                }
                if profile.id != GroupProfile.baseID {
                    Button("Удалить", systemImage: "trash", role: .destructive) {
                        removal = profile
                        confirmingRemoval = true
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Действия для \(profile.name)")
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(!model.canEditSelection)
        }
        .padding(.horizontal, 12)
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Дисплеи").font(.headline).accessibilityAddTraits(.isHeader)
            displayProfileRow
                .padding(14)
                .profileSettingsPanel()
            Text(displayHelp)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var displayProfileRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text("Профиль для текущих дисплеев").fixedSize().accessibilityHidden(true)
                Spacer(minLength: 0)
                displayProfilePicker
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Профиль для текущих дисплеев").accessibilityHidden(true)
                displayProfilePicker
            }
        }
    }

    private var displayProfilePicker: some View {
        Picker("Профиль для текущих дисплеев", selection: displayBinding) {
            Text("Без привязки").tag(nil as UUID?)
            ForEach(model.profiles.profiles) { profile in
                Text(profile.name).lineLimit(1).tag(Optional(profile.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .lineLimit(1)
        .frame(maxWidth: 180)
        .help(displayBinding.wrappedValue.flatMap { model.profiles.profile(for: $0)?.name } ?? "Без привязки")
        .disabled(model.displaySetup == nil || !model.canEditSelection)
    }

    private var displayHelp: String {
        if model.displaySetup == nil {
            return "macOS пока не определила конфигурацию экранов."
        }
        return "При подключении или отключении дисплея T‑MenuBar применяет привязку. Без неё действует последний профиль, выбранный вручную."
    }

    private var editorPresented: Binding<Bool> {
        Binding(get: { editor != nil }, set: { if !$0 { editor = nil } })
    }

    private var displayBinding: Binding<UUID?> {
        Binding(
            get: { model.profiles.assignedProfile(for: model.displaySetup) },
            set: { model.setDisplayProfile(id: $0) }
        )
    }
}

private extension View {
    func profileSettingsPanel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.primary.opacity(0.08))
                    .allowsHitTesting(false)
            }
    }
}

import EilandCore
import SwiftUI
import UniformTypeIdentifiers

struct NotesPage: View {
    static let fieldHeight: CGFloat = 38
    static let rowHeight: CGFloat = 42
    static let visibleRows = 4

    static func height(count: Int) -> CGFloat {
        8 + fieldHeight + 8 + (count == 0 ? 62 : min(CGFloat(count), CGFloat(visibleRows) + 0.45) * rowHeight) + 14
    }

    var model: IslandModel
    var store: NotesStore
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 8) {
            field
            if store.notes.isEmpty && store.deleted == nil { empty } else { list }
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
        .padding(.horizontal, -8)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) { notice.animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.ringing?.id) }
        .onAppear { typing = true }
        .onChange(of: model.keyboardRequests) { typing = true }
    }

    private var field: some View {
        @Bindable var store = store
        return HStack(spacing: 6) {
            TextField(text: $store.draft, prompt: Text(tr("Write something…", "Noteer iets…")).foregroundStyle(.white.opacity(0.45))) { EmptyView() }
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .tint(.yellow)
                .focused($typing)
                .onSubmit { model.commitNote(); typing = true }
                .accessibilityLabel(tr("New note", "Nieuwe notitie"))
            if store.draft.isEmpty {
                PasteButton(supportedContentTypes: [.fileURL, .image, .url, .utf8PlainText]) { providers in
                    Task { await model.paste(providers) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .dimmed(0.75)
                .frame(width: 26, height: 26)
                .help(tr("Paste what you copied", "Plak wat je gekopieerd hebt"))
                .accessibilityLabel(tr("Paste into notepad", "Plak op kladblok"))
            } else {
                if store.editing != nil {
                    Button { store.cancelEditing() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).dimmed(0.6)
                    }
                    .buttonStyle(RoundButton(size: 26))
                    .accessibilityLabel(tr("Cancel change", "Wijziging annuleren"))
                }
                Button { model.commitNote() } label: {
                    Image(systemName: store.editing == nil ? "arrow.up" : "checkmark")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                }
                .buttonStyle(RoundButton(background: .yellow, size: 26))
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(store.editing == nil ? tr("Add", "Voeg toe") : tr("Save", "Bewaar"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: Self.fieldHeight)
        .background(Capsule().fill(.white.opacity(typing ? 0.14 : 0.1)))
        .contentShape(Capsule())
        .onTapGesture { typing = true }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: store.draft.isEmpty)
    }

    private var empty: some View {
        VStack(spacing: 3) {
            Text(tr("Your notepad is empty", "Je kladblok is leeg")).font(.system(size: 13, weight: .medium)).dimmed(0.7)
            Text(tr("Drag text, links, pictures or files to the island", "Sleep tekst, links, foto's of bestanden naar het eiland")).font(.system(size: 12)).dimmed(0.45)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(store.notes) { note in
                    NoteRow(store: store, note: note) { typing = true }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.notes)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                // Shows that there is more below.
                LinearGradient(colors: [.black, store.notes.count > Self.visibleRows ? .clear : .black],
                               startPoint: .top, endPoint: .bottom).frame(height: 18)
            }
        }
    }

    @ViewBuilder private var notice: some View {
        if let alert = model.ringing {
            HStack(spacing: 10) {
                Label(tr("Timer is done", "Timer is klaar"), systemImage: "timer").foregroundStyle(.orange)
                Button { model.dismiss(alert.id) } label: { Text("Stop").foregroundStyle(.white) }.buttonStyle(.plain)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14).frame(height: 28)
            .background(Capsule().fill(Color(white: 0.17)))
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if store.failed {
            Label(tr("Could not save. Is the disk full?", "Bewaren lukt niet. Is de schijf vol?"), systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.yellow)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(Color(white: 0.17))).padding(.bottom, 8)
        } else if store.deleted != nil {
            HStack(spacing: 10) {
                Text(tr("Deleted", "Verwijderd")).dimmed(0.7)
                Button { store.undoDelete() } label: { Text(tr("Undo", "Zet terug")).foregroundStyle(.yellow) }.buttonStyle(.plain)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 14).frame(height: 28)
            .background(Capsule().fill(Color(white: 0.17)))
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct NoteRow: View {
    var store: NotesStore
    var note: Note
    var startTyping: () -> Void
    @State private var hovering = false

    private var isCopied: Bool { store.copied == note.id }

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(note.headline).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                Text(isCopied ? tr("Copied", "Gekopieerd") : subtitle).font(.system(size: 11))
                    .foregroundStyle(isCopied ? AnyShapeStyle(.green) : AnyShapeStyle(.white.opacity(0.45)))
                    .contentTransition(.opacity)
            }
            .lineLimit(1)
            .truncationMode(note.kind == .file ? .middle : .tail)
            Spacer(minLength: 4)
            if hovering {
                HStack(spacing: 0) {
                    if note.kind == .text {
                        button("pencil", tr("Edit", "Wijzig")) { store.edit(note); startTyping() }
                    } else {
                        button("arrow.up.right", "Open") { store.open(note) }
                    }
                    button("trash", tr("Delete", "Verwijder")) { store.delete(note) }
                }
                .transition(.opacity)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: NotesPage.rowHeight)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hovering ? 0.09 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { store.copy(note) }
        .onDrag { store.provider(for: note) }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.2), value: isCopied)
        .help(note.kind == .text ? note.text : tr("Click to copy, or drag to another app", "Klik om te kopiëren, of sleep naar een andere app"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(note.headline), \(subtitle)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.copy(note) }
        .accessibilityAction(named: tr("Delete", "Verwijder")) { store.delete(note) }
        .accessibilityAction(named: note.kind == .text ? tr("Edit", "Wijzig") : "Open") {
            if note.kind == .text { store.edit(note) } else { store.open(note) }
        }
    }

    @ViewBuilder private var icon: some View {
        if isCopied {
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
                .transition(.scale.combined(with: .opacity))
        } else if let image = store.image(for: note) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: note.kind == .image ? .fill : .fit)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: note.kind == .image ? 7 : 0, style: .continuous))
        } else {
            Image(systemName: note.kind == .link ? "link" : note.kind == .text ? "text.alignleft" : "doc")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(note.kind == .link ? .cyan : .yellow)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.1)))
        }
    }

    private var subtitle: String {
        let age = Date().timeIntervalSince(note.created)
        let time = age < 60 ? tr("Just now", "Zojuist") : note.created.formatted(.relative(presentation: .named).locale(Locale(identifier: speaksDutch ? "nl_NL" : "en_US")))
        guard note.kind == .link, note.title != nil, let host = Note.webAddress(note.text)?.host() else { return time }
        return "\(host.replacingOccurrences(of: "www.", with: "")), \(time.lowercased())"
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).dimmed(0.8)
        }
        .buttonStyle(RoundButton(size: 28))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// What the island shows while something is dragged towards it.
struct DropZone: View {
    var targeted: Bool
    var geometry: IslandGeometry
    var notchHeight: CGFloat

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "note.text.badge.plus").font(.system(size: 22, weight: .medium))
                .foregroundStyle(.yellow)
                .scaleEffect(targeted ? 1.12 : 1)
            Text(targeted ? tr("Drop to add to notepad", "Laat los voor je kladblok") : tr("Drag here for your notepad", "Sleep hierheen voor je kladblok"))
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.yellow.opacity(targeted ? 0.16 : 0.05))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.yellow.opacity(targeted ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [6, 5]))
        }
        .padding(.top, 4)
        .padding([.horizontal, .bottom], 12)
        .padding(.top, notchHeight)
        .frame(width: geometry.width, height: geometry.height)
        .animation(.spring(response: 0.3, dampingFraction: 0.65), value: targeted)
    }
}

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State var builder = Builder()

    var body: some View {
        Group {
            if let app = builder.createdApp {
                CreatedView(app: app, icon: builder.icon, onStartOver: builder.startOver)
            } else {
                FormView(builder: builder)
            }
        }
        .frame(width: 440)
        .alert("Something went wrong", isPresented: Binding(
            get: { builder.error != nil }, set: { if !$0 { builder.error = nil } })) {
        } message: { Text(builder.error ?? "") }
        .confirmationDialog("“\(builder.name)” already exists. Update it?", isPresented: $builder.asksToReplace) {
            Button("Update App") { Task { await builder.create(replacing: true) } }
        } message: { Text("You'll stay signed in. Its icon, address and options will be replaced.") }
    }
}

private struct FormView: View {
    @Bindable var builder: Builder
    @State private var isChoosingFolder = false
    @State private var isChoosingImage = false
    @FocusState private var addressIsFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                IconWell(builder: builder, isChoosing: $isChoosingImage)
                TextField("Website address", text: $builder.address, prompt: Text("example.com"))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .labelsHidden()
                    .autocorrectionDisabled()
                    .focused($addressIsFocused)
                    .onSubmit(create)
                Text(builder.note ?? "Enter a website to turn it into a Mac app.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                IconPicker(builder: builder, isChoosing: $isChoosingImage)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            Form {
                TextField("Name", text: $builder.name, prompt: Text("App name"))
                Picker("Open other websites in", selection: $builder.opensExternalLinksInBrowser) {
                    Text("Default browser").tag(true)
                    Text("This app").tag(false)
                }
                Toggle("Show back and forward buttons", isOn: $builder.showsToolbar)
                LabeledContent("Save in") {
                    Button((builder.folder.path as NSString).abbreviatingWithTildeInPath) { isChoosingFolder = true }
                        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                            if case .success(let folder) = result { builder.folder = folder }
                        }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            Button(action: create) {
                Text(builder.isCreating ? "Creating…" : "Create App").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!builder.canCreate)
            .padding([.horizontal, .bottom], 20)
        }
        .onAppear { addressIsFocused = true }
        .task(id: builder.address) { await builder.lookUpSite() }
        .onChange(of: builder.name) { builder.updateLetter() }
    }

    private func create() {
        guard builder.canCreate else { return }
        Task { await builder.create() }
    }
}

/// Shows the app's icon. Click it or drop an image on it to use a different one.
private struct IconWell: View {
    let builder: Builder
    @Binding var isChoosing: Bool
    @State private var isTargeted = false

    var body: some View {
        Button { isChoosing = true } label: {
            ZStack {
                if let icon = builder.icon {
                    Image(decorative: icon, scale: 1).resizable().interpolation(.high)
                        .opacity(builder.isLooking ? 0.4 : 1)
                } else {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .padding(12)
                    Image(systemName: "globe").font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
                        .opacity(builder.isLooking ? 0 : 1)
                }
                if builder.isLooking { ProgressView().controlSize(.small) }
            }
            .frame(width: 128, height: 128)
            .contentShape(.rect)
            .scaleEffect(isTargeted ? 1.06 : 1)
            .animation(.snappy, value: isTargeted)
        }
        .buttonStyle(.plain)
        .help("Click or drop an image to change the icon")
        .accessibilityLabel("App icon")
        .accessibilityHint("Chooses a different image")
        .dropDestination(for: URL.self) { files, _ in
            files.first.map(builder.useIcon(from:)) ?? false
        } isTargeted: { isTargeted = $0 }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image, .icns]) { result in
            if case .success(let file) = result { _ = builder.useIcon(from: file) }
        }
    }
}

/// The website's icons, a letter, and a way to choose any image.
private struct IconPicker: View {
    let builder: Builder
    @Binding var isChoosing: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(builder.iconChoices) { choice in
                let isSelected = choice.id == builder.selectedIcon
                Button { builder.selectIcon(choice.id) } label: {
                    Image(decorative: choice.image, scale: 1).resizable().interpolation(.high)
                        .frame(width: 40, height: 40)
                        .padding(3)
                        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear),
                                    in: .rect(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: isSelected ? 2 : 0)
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(choice.label)
                .accessibilityLabel(choice.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            Button("Choose Image…") { isChoosing = true }
                .padding(.leading, builder.iconChoices.isEmpty ? 0 : 6)
        }
        .frame(height: 46)
    }
}

private struct CreatedView: View {
    let app: URL
    let icon: CGImage?
    let onStartOver: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if let icon {
                Image(decorative: icon, scale: 1).resizable().interpolation(.high).frame(width: 144, height: 144)
            }
            Text("\(app.deletingPathExtension().lastPathComponent) is ready").font(.title2.weight(.semibold))
            Text("Saved in \((app.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath). Find it in Spotlight, or drag it to the Dock.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                Button("Open App") { NSWorkspace.shared.open(app) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.top, 12)
            Button("Make Another", action: onStartOver).buttonStyle(.link).padding(.top, 6)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

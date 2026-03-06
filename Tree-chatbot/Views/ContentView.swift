import SwiftUI
import SwiftData
internal import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel = ChatViewModel()
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var showExportSheet = false
    @State private var showNewProviderAlert = false

    @Query(sort: \ProviderConfig.createdAt)
    private var providers: [ProviderConfig]

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(viewModel: viewModel)
        } content: {
            TreeNavigatorView(viewModel: viewModel)
        } detail: {
            ChatView(viewModel: viewModel)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                toolbarButtons
            }
        }
        .onAppear {
            viewModel.loadConversations(context: modelContext)
            if viewModel.selectedConversation == nil {
                viewModel.selectedConversation = viewModel.conversations.first
                viewModel.selectLatestLeaf()
            }
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(viewModel: viewModel)
        }
        .alert("No Provider Configured", isPresented: $showNewProviderAlert) {
            Button("Open Settings") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add a provider in Settings before creating a chat.")
        }
    }

    @ViewBuilder
    private var toolbarButtons: some View {
        Button {
            if providers.isEmpty {
                showNewProviderAlert = true
            } else {
                let defaultProvider = providers.first { $0.isDefault } ?? providers.first!
                viewModel.createConversation(providerID: defaultProvider.id.uuidString)
            }
        } label: {
            Label("New Chat", systemImage: "plus")
        }
        .keyboardShortcut("n", modifiers: .command)

        Menu {
            Button("Export Current Path as Markdown") {
                showExportSheet = true
            }

            Button("Copy Current Path to Clipboard") {
                let text = viewModel.extractText()
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .disabled(viewModel.currentPath.isEmpty)

        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .disabled(viewModel.selectedConversation == nil)
    }
}

// MARK: - Export Sheet

struct ExportSheet: View {
    let viewModel: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var exportType: ExportType = .currentPath
    @State private var exportText = ""

    enum ExportType: String, CaseIterable {
        case currentPath = "Current Path"
        case fullTree = "Full Tree"
        case plainText = "Plain Text"
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Export Conversation")
                .font(.headline)

            Picker("Export Type", selection: $exportType) {
                ForEach(ExportType.allCases, id: \.self) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: exportType) { _, _ in generateExport() }

            ScrollView {
                Text(exportText)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
            .frame(minHeight: 300)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack {
                Button("Copy to Clipboard") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(exportText, forType: .string)
                }
                Spacer()
                Button("Save to File...") { saveToFile() }
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(width: 600, height: 500)
        .onAppear { generateExport() }
    }

    private func generateExport() {
        switch exportType {
        case .currentPath: exportText = viewModel.exportCurrentPath()
        case .fullTree: exportText = viewModel.exportFullTree()
        case .plainText: exportText = viewModel.extractText()
        }
    }

    private func saveToFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(viewModel.selectedConversation?.title ?? "export").md"
        if panel.runModal() == .OK, let url = panel.url {
            try? exportText.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

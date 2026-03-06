import SwiftUI
import SwiftData

struct SettingsView: View {
    var body: some View {
        TabView {
            ProvidersSettingsView()
                .tabItem {
                    Label("Providers", systemImage: "server.rack")
                }

            GeneralSettingsView()
                .tabItem {
                    Label("General", systemImage: "gear")
                }
        }
        .frame(width: 600, height: 450)
    }
}

// MARK: - Providers Settings

struct ProvidersSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ProviderConfig.createdAt) private var providers: [ProviderConfig]
    @State private var selectedProvider: ProviderConfig?
    @State private var showAddSheet = false

    var body: some View {
        HSplitView {
            // Provider list
            VStack(spacing: 0) {
                List(selection: Binding(
                    get: { selectedProvider?.id },
                    set: { id in selectedProvider = providers.first { $0.id == id } }
                )) {
                    ForEach(providers) { provider in
                        HStack {
                            Image(systemName: provider.providerType.iconName)
                                .frame(width: 20)
                            VStack(alignment: .leading) {
                                Text(provider.name)
                                    .font(.body)
                                Text(provider.providerType.rawValue)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if provider.isDefault {
                                Text("Default")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.blue.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.blue)
                            }
                        }
                        .tag(provider.id)
                    }
                }
                .listStyle(.sidebar)

                Divider()

                HStack {
                    Button { showAddSheet = true } label: {
                        Image(systemName: "plus")
                    }
                    Button {
                        if let provider = selectedProvider {
                            modelContext.delete(provider)
                            try? modelContext.save()
                            selectedProvider = providers.first
                        }
                    } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(selectedProvider == nil)
                    Spacer()
                }
                .padding(8)
            }
            .frame(minWidth: 180, maxWidth: 220)

            // Provider detail
            if let provider = selectedProvider {
                ProviderDetailView(provider: provider, allProviders: providers)
            } else {
                ContentUnavailableView(
                    "Select a Provider",
                    systemImage: "server.rack",
                    description: Text("Choose a provider from the list or add a new one")
                )
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddProviderSheet { newProvider in
                modelContext.insert(newProvider)
                if providers.isEmpty { newProvider.isDefault = true }
                try? modelContext.save()
                selectedProvider = newProvider
            }
        }
    }
}

// MARK: - Provider Detail

struct ProviderDetailView: View {
    @Bindable var provider: ProviderConfig
    let allProviders: [ProviderConfig]
    @Environment(\.modelContext) private var modelContext
    @State private var showKey = false

    var body: some View {
        Form {
            Section("Configuration") {
                TextField("Display Name", text: $provider.name)

                Picker("Type", selection: $provider.providerType) {
                    ForEach(ProviderType.allCases) { type in
                        Label(type.rawValue, systemImage: type.iconName).tag(type)
                    }
                }

                TextField("Base URL", text: $provider.baseURL, prompt: Text(provider.providerType.defaultBaseURL))

                if provider.providerType.requiresAPIKey {
                    HStack {
                        if showKey {
                            TextField("API Key", text: $provider.apiKey)
                        } else {
                            SecureField("API Key", text: $provider.apiKey)
                        }
                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.plain)
                    }
                }

                if provider.providerType.defaultModels.isEmpty {
                    TextField("Model", text: $provider.modelName)
                } else {
                    Picker("Model", selection: $provider.modelName) {
                        ForEach(provider.providerType.defaultModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    // Also allow custom input
                    TextField("Or enter custom model", text: $provider.modelName)
                        .font(.caption)
                }
            }

            Section {
                Toggle("Default Provider", isOn: Binding(
                    get: { provider.isDefault },
                    set: { newValue in
                        if newValue {
                            // Unset others
                            for p in allProviders where p.id != provider.id {
                                p.isDefault = false
                            }
                        }
                        provider.isDefault = newValue
                        try? modelContext.save()
                    }
                ))
            }
        }
        .formStyle(.grouped)
        .padding()
        .onChange(of: provider.providerType) { _, newType in
            if provider.baseURL.isEmpty || ProviderType.allCases.map(\.defaultBaseURL).contains(provider.baseURL) {
                provider.baseURL = newType.defaultBaseURL
            }
            if provider.modelName.isEmpty, let first = newType.defaultModels.first {
                provider.modelName = first
            }
        }
        .onChange(of: provider.name) { _, _ in try? modelContext.save() }
        .onChange(of: provider.apiKey) { _, _ in try? modelContext.save() }
        .onChange(of: provider.baseURL) { _, _ in try? modelContext.save() }
        .onChange(of: provider.modelName) { _, _ in try? modelContext.save() }
    }
}

// MARK: - Add Provider Sheet

struct AddProviderSheet: View {
    let onAdd: (ProviderConfig) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var type: ProviderType = .openAI
    @State private var apiKey = ""
    @State private var modelName = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Add Provider")
                .font(.headline)

            Form {
                Picker("Type", selection: $type) {
                    ForEach(ProviderType.allCases) { t in
                        Label(t.rawValue, systemImage: t.iconName).tag(t)
                    }
                }
                .onChange(of: type) { _, newType in
                    if name.isEmpty || ProviderType.allCases.map(\.rawValue).contains(name) {
                        name = newType.rawValue
                    }
                    modelName = newType.defaultModels.first ?? ""
                }

                TextField("Name", text: $name)

                if type.requiresAPIKey {
                    SecureField("API Key", text: $apiKey)
                }

                if !type.defaultModels.isEmpty {
                    Picker("Model", selection: $modelName) {
                        ForEach(type.defaultModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                } else {
                    TextField("Model Name", text: $modelName)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add") {
                    let config = ProviderConfig(
                        name: name.isEmpty ? type.rawValue : name,
                        providerType: type,
                        apiKey: apiKey,
                        baseURL: type.defaultBaseURL,
                        modelName: modelName
                    )
                    onAdd(config)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.isEmpty && type.requiresAPIKey && apiKey.isEmpty)
            }
        }
        .padding()
        .frame(width: 420)
        .onAppear {
            name = type.rawValue
            modelName = type.defaultModels.first ?? ""
        }
    }
}

// MARK: - General Settings

struct GeneralSettingsView: View {
    @AppStorage("fontSize") private var fontSize: Double = 14
    @AppStorage("streamResponses") private var streamResponses = true

    var body: some View {
        Form {
            Section("Display") {
                Slider(value: $fontSize, in: 10...24, step: 1) {
                    Text("Font Size: \(Int(fontSize))")
                }
            }

            Section("Behavior") {
                Toggle("Stream responses", isOn: $streamResponses)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

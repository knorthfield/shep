import SwiftUI

/// The keys of the settings in UserDefaults.
enum SettingsKey {
    /// The path of the `hc` command. Empty: Shep finds it.
    static let hcPath = "HcPath"
    static let playsSounds = "PlaysSounds"
    static let showsNotifications = "ShowsNotifications"
    static let fontSize = "FontSize"
    /// The font family of the terminals. Empty: the monospaced font of macOS.
    static let fontName = "FontName"
    static let pausedMachines = "PausedMachines"
    /// The names of the machines that show the pause controls.
    static let pausableMachines = "PausableMachines"

    static let standardFontSize = 13.0

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [playsSounds: true, showsNotifications: true, fontSize: standardFontSize])
    }
}

/// The panes of the Settings window.
enum SettingsPane: String {
    case general = "General"
    case terminal = "Terminal"
    case alerts = "Alerts"
    case machines = "Machines"

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .terminal: "terminal"
        case .alerts: "bell.badge"
        case .machines: "xserve"
        }
    }
}

/// The Settings window: a tab for each pane in the toolbar, as in most Mac apps.
struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView(selection: $model.settingsPane) {
            Form { GeneralSettings() }
                .settingsPane(.general)
            Form { TerminalSettings() }
                .settingsPane(.terminal)
            Form { AlertSettings() }
                .settingsPane(.alerts)
            // The list of machines can be long: the form scrolls when it is higher than this.
            Form { MachineSettings(model: model) }
                .formStyle(.grouped)
                .frame(width: 600)
                .frame(maxHeight: 440)
                .fixedSize(horizontal: false, vertical: true)
                .tabItem { Label(SettingsPane.machines.rawValue, systemImage: SettingsPane.machines.symbol) }
                .tag(SettingsPane.machines)
        }
    }
}

private extension View {
    /// A short pane: as high as its contents.
    func settingsPane(_ pane: SettingsPane) -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 600)
            .fixedSize(horizontal: false, vertical: true)
            .tabItem { Label(pane.rawValue, systemImage: pane.symbol) }
            .tag(pane)
    }
}

private struct GeneralSettings: View {
    @AppStorage(SettingsKey.hcPath) private var hcPath = ""

    var body: some View {
        Section {
            TextField("Path of hc", text: $hcPath, prompt: Text("Found automatically"))
        } header: {
            Text("herdr-core")
        } footer: {
            Text("Shep controls herdr-core through its `hc` command. Set the path only if Shep does not find it.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct TerminalSettings: View {
    /// The font families where each character has the same width.
    private static let fixedWidthFamilies = NSFontManager.shared.availableFontFamilies.filter { family in
        NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12)?.isFixedPitch == true
    }

    @AppStorage(SettingsKey.fontName) private var fontName = ""
    @AppStorage(SettingsKey.fontSize) private var fontSize = SettingsKey.standardFontSize

    var body: some View {
        Section {
            Picker("Font", selection: $fontName) {
                Text("System Monospaced").tag("")
                Divider()
                ForEach(Self.fixedWidthFamilies, id: \.self) { family in
                    Text(family).tag(family)
                }
            }
            Stepper("Font size: \(Int(fontSize)) pt", value: $fontSize, in: 9...24)
        } footer: {
            Text("Terminals that are open keep their font until Shep starts again.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct AlertSettings: View {
    @AppStorage(SettingsKey.playsSounds) private var playsSounds = true
    @AppStorage(SettingsKey.showsNotifications) private var showsNotifications = true

    var body: some View {
        Section {
            Toggle("Play a sound", isOn: $playsSounds)
            Toggle("Show a notification", isOn: $showsNotifications)
        } footer: {
            Text("Shep alerts you when an agent needs you or stops work. The notification shows only if you do not look at the agent.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct MachineSettings: View {
    let model: AppModel
    @State private var newMachineTarget = ""
    @State private var machineError: String?
    @State private var isAddingMachine = false
    /// The target that the user tried to add, if that machine has no hc.
    @State private var targetWithoutHc: String?

    var body: some View {
        Section {
            ForEach(model.machines) { machine in
                LabeledContent(machine.name) {
                    Text(Self.description(of: machine))
                        .foregroundStyle(machine.state == .connected ? .secondary : .primary)
                    Toggle("Can Pause", isOn: Binding(
                        get: { model.pausableMachines.contains(machine.name) },
                        set: { model.setCanPause($0, machine: machine.name) }
                    ))
                    .toggleStyle(.checkbox)
                    if model.pausableMachines.contains(machine.name) {
                        Button("Pause") { model.pauseMachine(machine) }
                    }
                    Button("Remove") { model.removeMachine(machine) }
                }
            }
            ForEach(model.pausedMachines) { machine in
                LabeledContent(machine.name) {
                    Text(model.resumingMachine == machine.name ? "Connecting…" : "Paused")
                        .foregroundStyle(.secondary)
                    Button("Resume") { resume(machine) }
                        .disabled(model.resumingMachine != nil)
                    Button("Remove") { model.removeMachine(machine) }
                }
            }
            LabeledContent("Add a machine") {
                TextField("SSH target", text: $newMachineTarget, prompt: Text("user@host"))
                    .labelsHidden()
                    .frame(width: 180)
                    .onSubmit(addMachine)
                Button("Add", action: addMachine)
                    .disabled(Machine.target(fromInput: newMachineTarget).isEmpty || isAddingMachine)
            }
            if let targetWithoutHc {
                LabeledContent {
                    Button(isAddingMachine ? "Installing…" : "Install and Add") { installHcAndAddMachine(target: targetWithoutHc) }
                        .disabled(isAddingMachine)
                } label: {
                    Text("herdr-core is not installed on \(targetWithoutHc).")
                    Text("Shep can copy the hc command of this Mac to it, then add the machine.")
                }
            }
            if let machineError {
                Text(machineError)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        } footer: {
            Text("A machine is a computer that you connect to with SSH, as in `ssh user@host`. It must have herdr-core. Its spaces and agents show in the sidebar. Select Can Pause for a machine that must not stay connected, for example a virtual machine. Pause that machine to stop the connection to it: its terminals continue to run, and they show again when you resume it.")
                .foregroundStyle(.secondary)
        }
    }

    private static func description(of machine: Machine) -> String {
        switch machine.state {
        case .connected: "Connected"
        case .connecting: "Connecting…"
        case .needsLogin: "SSH needs a login. \(machine.reason)"
        case .unreachable: "Not reachable. \(machine.reason)"
        }
    }

    private func addMachine() {
        guard !Machine.target(fromInput: newMachineTarget).isEmpty else { return }
        let target = Machine.target(fromInput: newMachineTarget)
        isAddingMachine = true
        machineError = nil
        targetWithoutHc = nil
        Task {
            let error = await model.addMachine(target: target)
            if error?.kind == "hc_missing" {
                targetWithoutHc = target
            } else {
                machineError = error?.text
            }
            if error == nil { newMachineTarget = "" }
            isAddingMachine = false
        }
    }

    private func installHcAndAddMachine(target: String) {
        isAddingMachine = true
        machineError = nil
        Task {
            machineError = await model.installHcAndAddMachine(target: target)
            if machineError == nil {
                targetWithoutHc = nil
                newMachineTarget = ""
            }
            isAddingMachine = false
        }
    }

    private func resume(_ machine: Machine) {
        machineError = nil
        targetWithoutHc = nil
        Task { machineError = await model.resumeMachine(machine) }
    }
}

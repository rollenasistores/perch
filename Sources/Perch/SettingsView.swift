import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: NotchModel
    @Bindable private var prefs = Prefs.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Accent", selection: $prefs.theme) {
                    ForEach(Prefs.Theme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Size", selection: $prefs.size) {
                    ForEach(Prefs.Size.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Open when the pointer reaches the notch", isOn: $prefs.openOnHover)
                if !prefs.openOnHover {
                    caption("Click the notch to open it. Dragging a file onto it still opens the shelf.")
                }
            }

            Section("Tabs") {
                ForEach(NotchTab.allCases.filter { $0 != .home }) { tab in
                    Toggle(tab.title, isOn: Binding(
                        get: { !prefs.hiddenTabs.contains(tab.rawValue) },
                        set: { show in
                            if show { prefs.hiddenTabs.remove(tab.rawValue) } else { prefs.hiddenTabs.insert(tab.rawValue) }
                        }
                    ))
                }
            }

            Section("Notch alerts") {
                Toggle("Pop out for new tracks, charging and audio devices", isOn: $prefs.showPeeks)
                Toggle("Show volume and brightness in the notch", isOn: $prefs.showHUD)
                Toggle("Replace the system volume and brightness overlay", isOn: $prefs.replaceSystemHUD)
                    .disabled(!prefs.showHUD)
                if prefs.showHUD, prefs.replaceSystemHUD {
                    TimelineView(.periodic(from: .now, by: 2)) { _ in
                        if MediaKeyTap.isTrusted {
                            caption("Perch handles the volume and brightness keys itself.")
                        } else {
                            HStack {
                                caption("Needs the Accessibility permission to take over those keys.")
                                Spacer()
                                Button("Grant access") { MediaKeyTap.requestTrust() }
                            }
                        }
                    }
                } else if prefs.showHUD {
                    caption("Volume changes show in the notch alongside the system overlay.")
                }
            }

            Section("AI usage") {
                HStack {
                    Text("Session budget")
                    Spacer()
                    TextField("", value: $prefs.sessionBudgetMillions, format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text("M tokens").foregroundStyle(.secondary)
                }
                caption("Dollar figures are what the tokens would cost at API list prices; a Claude subscription is not billed that way.")
                caption("Your own limit for a 5-hour Claude Code session. Perch shows the percentage used and warns at 80% and 95%. Leave at 0 for no budget.")
            }

            Section("Calendar") {
                Toggle("Show the next event on Home", isOn: Binding(
                    get: { prefs.showCalendar },
                    set: { show in
                        prefs.showCalendar = show
                        if show { model.calendar.requestAccess() } else { model.calendar.refresh() }
                    }
                ))
                if prefs.showCalendar, model.calendar.denied {
                    caption("Calendar access was refused. Allow Perch under System Settings › Privacy & Security › Calendars.")
                }
            }

            Section("Claude Code approvals") {
                Toggle("Answer permission prompts from the notch", isOn: Binding(
                    get: { model.approvals.hookInstalled },
                    set: { model.approvals.setHookInstalled($0) }
                ))
                caption("Adds a PermissionRequest hook to ~/.claude/settings.json (a backup is saved next to it). New Claude Code sessions then send their prompts here; if Perch is closed or you don't answer within a minute, the prompt appears in the terminal as usual.")
                if !model.approvals.rules.isEmpty {
                    DisclosureGroup("Always allowed commands (\(model.approvals.rules.count))") {
                        ForEach(model.approvals.rules) { rule in
                            HStack {
                                Text(rule.summary)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Remove") { model.approvals.removeRule(rule) }
                                    .controlSize(.small)
                            }
                        }
                        Button("Remove all") { model.approvals.removeAllRules() }
                            .controlSize(.small)
                    }
                    caption("These exact commands pass without asking. Anything that differs by a single character is asked again.")
                }
                if let error = model.approvals.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            NSLog("Perch: launch at login failed: \(error.localizedDescription)")
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                ))
                HStack {
                    Spacer()
                    Button("Quit Perch") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

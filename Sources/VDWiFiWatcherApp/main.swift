import SwiftUI
import AppKit
import Foundation

// MARK: - Configuration

let WATCHER_BUNDLE_ID = "com.virtualdesktop.streamer"
let LAUNCHD_LABEL = "local.vd-wifi-watcher-native"
let LOG_FILE = "/tmp/vd-wifi-watcher-native.log"
let WIFI_DEVICE = "en0"

// MARK: - Preferences Storage

class PreferencesManager: ObservableObject {
    @Published var runOnStartup: Bool {
        didSet {
            UserDefaults.standard.set(runOnStartup, forKey: "runOnStartup")
            updateLaunchAtLogin()
        }
    }
    
    @Published var showInDock: Bool {
        didSet {
            UserDefaults.standard.set(showInDock, forKey: "showInDock")
        }
    }
    
    @Published var isInstalled: Bool = false
    @Published var isWatcherRunning: Bool = false
    @Published var lastLogEntry: String = ""
    
    init() {
        self.runOnStartup = UserDefaults.standard.bool(forKey: "runOnStartup")
        self.showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        self.isInstalled = Self.checkIfInstalled()
        self.isWatcherRunning = Self.checkIfWatcherRunning()
        
        // Refresh status periodically
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                self?.isWatcherRunning = Self.checkIfWatcherRunning()
                self?.lastLogEntry = Self.readLastLogEntry()
            }
        }
    }
    
    static func checkIfInstalled() -> Bool {
        let plistPath = NSHomeDirectory() + "/Library/LaunchAgents/\(LAUNCHD_LABEL).plist"
        return FileManager.default.fileExists(atPath: plistPath)
    }
    
    static func checkIfWatcherRunning() -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = ["list", LAUNCHD_LABEL]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
    
    static func readLastLogEntry() -> String {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: LOG_FILE)) else {
            return ""
        }
        
        guard let content = String(data: data, encoding: .utf8) else {
            return ""
        }
        
        let lines = content.split(separator: "\n", omittingEmptySubsequences: true)
        return String(lines.last ?? "")
    }
    
    private func updateLaunchAtLogin() {
        // This is handled by the launchd plist's RunAtLoad key
        // We just need to ensure it's set correctly when installed
    }
}

// MARK: - Installation Management

class InstallationManager {
    static let shared = InstallationManager()
    
    let watcherExecutablePath = Bundle.main.bundlePath + "/Contents/Helpers/vd-wifi-watcher-native-watcher"
    let plistPath = NSHomeDirectory() + "/Library/LaunchAgents/\(LAUNCHD_LABEL).plist"
    let watcherInstallPath = NSHomeDirectory() + "/Library/Application Support/vd-wifi-watcher-native/vd-wifi-watcher-native-watcher"
    
    func install() throws {
        // Create directories
        try FileManager.default.createDirectory(
            atPath: NSHomeDirectory() + "/Library/Application Support/vd-wifi-watcher-native",
            withIntermediateDirectories: true
        )
        
        // Copy watcher executable
        try? FileManager.default.removeItem(atPath: watcherInstallPath)
        try FileManager.default.copyItem(atPath: watcherExecutablePath, toPath: watcherInstallPath)
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: watcherInstallPath)
        } catch {}
        
        // Generate and install plist
        let plist = generateLaunchPlist(executablePath: watcherInstallPath)
        
        try? FileManager.default.removeItem(atPath: plistPath)
        FileManager.default.createFile(
            atPath: plistPath,
            contents: plist.data(using: .utf8),
            attributes: nil
        )
        
        // Load launchd agent
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        task.arguments = ["load", plistPath]
        try task.run()
        task.waitUntilExit()
    }
    
    func uninstall() throws {
        // Unload launchd agent
        let unloadTask = Process()
        unloadTask.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        unloadTask.arguments = ["unload", plistPath]
        try? unloadTask.run()
        unloadTask.waitUntilExit()
        
        // Remove files
        try? FileManager.default.removeItem(atPath: plistPath)
        try? FileManager.default.removeItem(atPath: watcherInstallPath)
        try? FileManager.default.removeItem(atPath: LOG_FILE)
        
        // Clean up app support directory if empty
        let appSupportPath = NSHomeDirectory() + "/Library/Application Support/vd-wifi-watcher-native"
        try? FileManager.default.removeItem(atPath: appSupportPath)
    }
    
    private func generateLaunchPlist(executablePath: String) -> String {
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(LAUNCHD_LABEL)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(executablePath)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardOutPath</key>
            <string>\(LOG_FILE)</string>
            <key>StandardErrorPath</key>
            <string>\(LOG_FILE)</string>
        </dict>
        </plist>
        """
    }
}

// MARK: - UI Views

struct PreferencesView: View {
    @ObservedObject var preferences: PreferencesManager
    @State private var showUninstallConfirmation = false
    @State private var uninstallError: String?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("vd-wifi-watcher Preferences")
                .font(.system(size: 16, weight: .semibold))
            
            Divider()
            
            // Status Section
            VStack(alignment: .leading, spacing: 8) {
                Text("Status")
                    .font(.caption)
                    .foregroundColor(.gray)
                
                HStack {
                    Circle()
                        .fill(preferences.isWatcherRunning ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    
                    Text(preferences.isInstalled ? 
                         (preferences.isWatcherRunning ? "Watcher Running" : "Watcher Stopped") : 
                         "Not Installed")
                        .font(.system(size: 13))
                }
                
                if !preferences.lastLogEntry.isEmpty {
                    Text(preferences.lastLogEntry)
                        .font(.caption)
                        .foregroundColor(.gray)
                        .lineLimit(2)
                }
            }
            
            Divider()
            
            // Settings Section
            if preferences.isInstalled {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Settings")
                        .font(.caption)
                        .foregroundColor(.gray)
                    
                    Toggle("Run on startup", isOn: $preferences.runOnStartup)
                        .font(.system(size: 13))
                    
                    Toggle("Show in dock", isOn: $preferences.showInDock)
                        .font(.system(size: 13))
                }
                
                Divider()
            }
            
            // Action Buttons
            HStack(spacing: 8) {
                if !preferences.isInstalled {
                    Button("Install") {
                        installWatcher(preferences: preferences)
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("View Logs...") {
                        openLogs()
                    }
                }
                
                Spacer()
                
                if preferences.isInstalled {
                    Button("Uninstall...") {
                        showUninstallConfirmation = true
                    }
                    .foregroundColor(.red)
                }
            }
            .font(.system(size: 13))
            
            Spacer()
        }
        .padding(16)
        .frame(width: 380, height: 320)
        .confirmationDialog(
            "Uninstall vd-wifi-watcher?",
            isPresented: $showUninstallConfirmation,
            presenting: true
        ) { _ in
            Button("Uninstall", role: .destructive) {
                uninstallWatcher(preferences: preferences)
            }
            Button("Cancel", role: .cancel) { }
        } message: { _ in
            Text("This will remove the watcher from launchd and delete all associated files. This action cannot be undone.")
        }
    }
    
    private func installWatcher(preferences: PreferencesManager) {
        do {
            try InstallationManager.shared.install()
            preferences.isInstalled = true
            preferences.isWatcherRunning = PreferencesManager.checkIfWatcherRunning()
        } catch {
            uninstallError = "Failed to install: \(error.localizedDescription)"
        }
    }
    
    private func uninstallWatcher(preferences: PreferencesManager) {
        do {
            try InstallationManager.shared.uninstall()
            preferences.isInstalled = false
            preferences.isWatcherRunning = false
            preferences.runOnStartup = false
        } catch {
            uninstallError = "Failed to uninstall: \(error.localizedDescription)"
        }
    }
    
    private func openLogs() {
        NSWorkspace.shared.open(URL(fileURLWithPath: LOG_FILE))
    }
}

// MARK: - Menu Bar Integration

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var preferencesWindow: NSWindow?
    var preferencesManager: PreferencesManager?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from dock if preference says so
        let preferencesManager = PreferencesManager()
        self.preferencesManager = preferencesManager
        
        if !preferencesManager.showInDock {
            NSApp.setActivationPolicy(.accessory)
        }
        
        // Set up menu bar
        setupMenuBar()
        
        // Show preferences window on first launch or if not installed
        if !preferencesManager.isInstalled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.showPreferences()
            }
        }
    }
    
    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        guard let button = statusItem?.button else { return }
        button.title = "⚙️"
        
        let menu = NSMenu()
        
        // Status item
        let statusLabel = NSMenuItem()
        updateStatusLabel(statusLabel)
        menu.addItem(statusLabel)
        
        menu.addItem(NSMenuItem.separator())
        
        // Preferences
        menu.addItem(
            withTitle: "Open Preferences...",
            action: #selector(showPreferences),
            keyEquivalent: ","
        )
        
        // Quit
        menu.addItem(
            withTitle: "Quit",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        
        statusItem?.menu = menu
        
        // Update status periodically
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self, let statusLabel = menu.items.first else { return }
            DispatchQueue.main.async {
                self.updateStatusLabel(statusLabel)
            }
        }
    }
    
    private func updateStatusLabel(_ item: NSMenuItem) {
        let isRunning = PreferencesManager.checkIfWatcherRunning()
        let isInstalled = PreferencesManager.checkIfInstalled()
        
        if isInstalled {
            item.title = isRunning ? "Status: Running" : "Status: Stopped"
        } else {
            item.title = "Status: Not Installed"
        }
    }
    
    @objc func showPreferences() {
        if let window = preferencesWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        guard let preferencesManager = preferencesManager else { return }
        
        let preferencesView = PreferencesView(preferences: preferencesManager)
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        
        window.center()
        window.title = "vd-wifi-watcher"
        window.contentView = NSHostingView(rootView: preferencesView)
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        
        NSApp.activate(ignoringOtherApps: true)
        
        self.preferencesWindow = window
    }
}

// MARK: - App Entry Point

@main
struct VDWiFiWatcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

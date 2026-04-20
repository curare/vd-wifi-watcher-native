import Foundation
import AppKit

// MARK: - Configuration

let TARGET_BUNDLE_ID = "com.virtualdesktop.streamer"
let LOG_FILE = "/tmp/vd-wifi-watcher-native.log"
let WIFI_DEVICE = "en0"
let HEARTBEAT_INTERVAL: TimeInterval = 300  // 5 minutes

// MARK: - Logger

class Logger {
    static let shared = Logger()
    
    private let fileHandle: FileHandle?
    private let lock = NSLock()
    
    init() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: LOG_FILE) {
            fileManager.createFile(atPath: LOG_FILE, contents: nil, attributes: [.protectionKey: FileProtectionType.none])
        }
        self.fileHandle = FileHandle(forWritingAtPath: LOG_FILE)
        self.fileHandle?.seekToEndOfFile()
    }
    
    func log(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let formatted = "[\(timestamp)] \(message)\n"
        
        if let data = formatted.data(using: .utf8) {
            fileHandle?.write(data)
            fileHandle?.synchronizeFile()
        }
        
        print(formatted, terminator: "")
    }
    
    deinit {
        try? fileHandle?.close()
    }
}

// MARK: - Wi-Fi Control

class WiFiController {
    static let shared = WiFiController()
    
    func isOn() -> Bool? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = ["-getairportpower", WIFI_DEVICE]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        
        do {
            try task.run()
            task.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return output.contains("On")
            }
        } catch {
            Logger.shared.log("ERROR: Failed to check Wi-Fi status: \(error)")
        }
        
        return nil
    }
    
    func setOn(_ on: Bool) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        task.arguments = ["-setairportpower", WIFI_DEVICE, on ? "on" : "off"]
        
        let errorPipe = Pipe()
        task.standardError = errorPipe
        task.standardOutput = Pipe()
        
        do {
            try task.run()
            task.waitUntilExit()
            
            if task.terminationStatus == 0 {
                return true
            } else {
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let errorMsg = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                Logger.shared.log("ERROR: Failed to set Wi-Fi \(on ? "on" : "off"): \(errorMsg.trimmingCharacters(in: .whitespacesAndNewlines))")
                return false
            }
        } catch {
            Logger.shared.log("ERROR: Failed to execute networksetup: \(error)")
            return false
        }
    }
}

// MARK: - Process Observer

class ProcessObserver {
    static let shared = ProcessObserver()
    
    var onAppLaunched: (() -> Void)?
    var onAppTerminated: (() -> Void)?
    
    private var launchToken: NSObjectProtocol?
    private var terminateToken: NSObjectProtocol?
    
    init() {
        setupNotificationObservers()
    }
    
    private func setupNotificationObservers() {
        let workspace = NSWorkspace.shared
        let notificationCenter = workspace.notificationCenter
        
        launchToken = notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == TARGET_BUNDLE_ID {
                Logger.shared.log("Detected VD Streamer launch")
                self?.onAppLaunched?()
            }
        }
        
        terminateToken = notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == TARGET_BUNDLE_ID {
                Logger.shared.log("Detected VD Streamer termination")
                self?.onAppTerminated?()
            }
        }
    }
    
    func isTargetAppRunning() -> Bool {
        let workspace = NSWorkspace.shared
        for app in workspace.runningApplications {
            if app.bundleIdentifier == TARGET_BUNDLE_ID {
                return true
            }
        }
        return false
    }
    
    deinit {
        if let launchToken = launchToken {
            NSWorkspace.shared.notificationCenter.removeObserver(launchToken)
        }
        if let terminateToken = terminateToken {
            NSWorkspace.shared.notificationCenter.removeObserver(terminateToken)
        }
    }
}

// MARK: - State Tracker

class StateTracker {
    static let shared = StateTracker()
    
    var wifiWasOn: Bool = false
    var vdWasRunning: Bool = false
    var consecutiveErrors: Int = 0
    let maxConsecutiveErrors = 10
    
    private let lock = NSLock()
    
    func recordWiFiWasOn(_ on: Bool) {
        lock.lock()
        defer { lock.unlock() }
        wifiWasOn = on
    }
    
    func recordVDWasRunning(_ running: Bool) {
        lock.lock()
        defer { lock.unlock() }
        vdWasRunning = running
    }
    
    func recordError() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        consecutiveErrors += 1
        return consecutiveErrors >= maxConsecutiveErrors
    }
    
    func resetErrors() {
        lock.lock()
        defer { lock.unlock() }
        consecutiveErrors = 0
    }
}

// MARK: - Main Watcher

class WiFiWatcher {
    private let observer = ProcessObserver.shared
    private let wifiController = WiFiController.shared
    private let state = StateTracker.shared
    private var lastHeartbeat = Date()
    
    func start() {
        Logger.shared.log("Started vd-wifi-watcher-native (PID: \(ProcessInfo.processInfo.processIdentifier))")
        
        signal(SIGTERM) { _ in
            Logger.shared.log("Received SIGTERM, shutting down gracefully")
            exit(0)
        }
        signal(SIGINT) { _ in
            Logger.shared.log("Received SIGINT, shutting down gracefully")
            exit(0)
        }
        
        let isRunning = observer.isTargetAppRunning()
        if isRunning {
            state.recordVDWasRunning(true)
            Logger.shared.log("VD Streamer already running on startup; monitoring without toggling")
        } else {
            Logger.shared.log("Watching for VD Streamer to launch")
        }
        
        observer.onAppLaunched = { [weak self] in
            self?.handleVDLaunched()
        }
        
        observer.onAppTerminated = { [weak self] in
            self?.handleVDTerminated()
        }
        
        runMainLoop()
    }
    
    private func handleVDLaunched() {
        if state.vdWasRunning {
            return
        }
        
        state.recordVDWasRunning(true)
        
        if let isOn = wifiController.isOn() {
            if isOn {
                state.recordWiFiWasOn(true)
                if wifiController.setOn(false) {
                    Logger.shared.log("VD launched — Wi-Fi disabled")
                    state.resetErrors()
                } else {
                    if state.recordError() {
                        Logger.shared.log("FATAL: Too many consecutive errors. Exiting.")
                        exit(1)
                    }
                }
            } else {
                Logger.shared.log("VD launched — Wi-Fi was already off")
                state.resetErrors()
            }
        } else {
            Logger.shared.log("ERROR: Could not determine Wi-Fi state on VD launch")
            if state.recordError() {
                Logger.shared.log("FATAL: Too many consecutive errors. Exiting.")
                exit(1)
            }
        }
    }
    
    private func handleVDTerminated() {
        if !state.vdWasRunning {
            return
        }
        
        state.recordVDWasRunning(false)
        
        if state.wifiWasOn {
            if wifiController.setOn(true) {
                Logger.shared.log("VD quit — Wi-Fi restored")
                state.resetErrors()
            } else {
                if state.recordError() {
                    Logger.shared.log("FATAL: Too many consecutive errors. Exiting.")
                    exit(1)
                }
            }
        } else {
            Logger.shared.log("VD quit — Wi-Fi was off before, leaving it off")
            state.resetErrors()
        }
        
        state.recordWiFiWasOn(false)
    }
    
    private func runMainLoop() {
        let runLoop = RunLoop.current
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            let now = Date()
            if now.timeIntervalSince(self?.lastHeartbeat ?? now) >= HEARTBEAT_INTERVAL {
                Logger.shared.log("Heartbeat: monitoring (VD_WAS_RUNNING=\(StateTracker.shared.vdWasRunning), WIFI_WAS_ON=\(StateTracker.shared.wifiWasOn))")
                self?.lastHeartbeat = now
            }
        }
        
        runLoop.add(timer, forMode: .common)
        runLoop.run()
    }
}

// MARK: - Entry Point

let watcher = WiFiWatcher()
watcher.start()

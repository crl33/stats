//
//  main.swift
//  Disk
//
//  Created by Serhiy Mytrovtsiy on 07/05/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

public struct stats: Codable {
    var read: Int64 = 0
    var write: Int64 = 0
    
    var readBytes: Int64 = 0
    var writeBytes: Int64 = 0
}

public struct smart_t: Codable {
    var temperature: Int = 0
    var life: Int = 0
    var totalRead: Int64 = 0
    var totalWritten: Int64 = 0
    var powerCycles: Int = 0
    var powerOnHours: Int = 0
    var criticalWarning: Int? = nil
    var availableSpare: Int? = nil
    var spareThreshold: Int? = nil
    var unsafeShutdowns: Int? = nil
    var mediaErrors: Int64? = nil
}

internal func smartCriticalWarnings(_ value: Int) -> [String] {
    var list: [String] = []
    if value & 0x01 != 0 { list.append(localizedString("Spare below threshold")) }
    if value & 0x02 != 0 { list.append(localizedString("Temperature out of range")) }
    if value & 0x04 != 0 { list.append(localizedString("Reliability degraded")) }
    if value & 0x08 != 0 { list.append(localizedString("Read-only mode")) }
    if value & 0x10 != 0 { list.append(localizedString("Backup failed")) }
    return list
}

public struct drive: Codable {
    var uuid: String = ""
    var mediaName: String = ""
    var BSDName: String = ""
    
    var root: Bool = false
    var removable: Bool = false
    
    var model: String = ""
    var path: URL?
    var connectionType: String = ""
    var fileSystem: String = ""
    var writable: Bool = true
    var encrypted: Bool = false
    
    var size: Int64 = 1
    var free: Int64 = 0
    
    var activity: stats = stats()
    var smart: smart_t? = nil
    
    public var percentage: Double {
        let total = self.size
        let free = self.free
        var usedSpace = total - free
        if usedSpace < 0 {
            usedSpace = 0
        }
        if total == 0 {
            return 0
        }
        return Double(usedSpace) / Double(total)
    }
    
    public var popupState: Bool {
        Store.shared.bool(key: "Disk_\(self.uuid)_popup", defaultValue: true)
    }
    
    public func remote() -> String {
        let id = self.root ? disk_s.startupVolumeGroupID ?? self.uuid : self.uuid
        return "\(id),\(self.size),\(self.size-self.free),,\(self.activity.read),\(self.activity.write)"
    }
}

public class Disks: Codable, RemoteType, HistoryValues {
    private var queue: DispatchQueue = DispatchQueue(label: "eu.exelban.Stats.Disk.SynchronizedArray")
    private var _array: [drive] = []
    public var array: [drive] {
        get { self.queue.sync { self._array } }
        set { self.queue.sync { self._array = newValue } }
    }
    
    enum CodingKeys: String, CodingKey {
        case array
    }
    
    required public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.array = try container.decode(Array<drive>.self, forKey: CodingKeys.array)
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.array, forKey: .array)
    }
    
    init(_ array: [drive] = []) {
        self._array = array
    }
    
    public var count: Int {
        self.queue.sync { self._array.count }
    }
    
    public var historyValues: [String: Double] {
        var values: [String: Double] = [:]
        for disk in self.array {
            values["\(disk.uuid).read"] = Double(disk.activity.read)
            values["\(disk.uuid).write"] = Double(disk.activity.write)
        }
        return values
    }
    
    public func first(where predicate: (drive) -> Bool) -> drive? {
        return self.array.first(where: predicate)
    }
    
    public func index(where predicate: (drive) -> Bool) -> Int? {
        return self.array.firstIndex(where: predicate)
    }
    
    public func map<ElementOfResult>(_ transform: (drive) -> ElementOfResult?) -> [ElementOfResult] {
        return self.array.compactMap(transform)
    }
    
    public func filter(where isIncluded: (drive) -> Bool) -> [drive] {
        return self.array.filter(isIncluded)
    }
    
    public func reversed() -> [drive] {
        return self.array.reversed()
    }
    
    func forEach(_ body: (drive) -> Void) {
        self.array.forEach(body)
    }
    
    public func append( _ element: drive) {
        if !self.array.contains(where: {$0.BSDName == element.BSDName}) {
            self.array.append(element)
        }
    }
    
    public func remove(at index: Int) {
        self.array.remove(at: index)
    }
    
    public func sort() {
        self.array.sort{ $1.removable }
    }
    
    func updateFreeSize(_ idx: Int, newValue: Int64) {
        self.array[idx].free = newValue
    }
    
    func updateSMARTData(_ idx: Int, smart: smart_t?) {
        self.array[idx].smart = smart
    }
    
    public func remote() -> String? {
        let arr = self.array.filter({ !$0.removable })
        var string = "\(arr.count)"
        for v in arr {
            string += ",\(v.remote())"
        }
        string += "$"
        return string
    }
}

public struct Disk_process: Process_p, Codable {
    public var base: DataSizeBase {
        DataSizeBase(rawValue: Store.shared.string(key: "\(ModuleType.disk.stringValue)_base", defaultValue: "byte")) ?? .byte
    }
    public var speedUnit: String {
        networkSpeedUnit(from: Store.shared.string(key: "\(ModuleType.disk.stringValue)_speedUnit", defaultValue: NetworkSpeedUnitAuto)).key
    }
    
    public var pid: Int
    public var name: String
    public var icon: NSImage {
        ProcessIconCache.shared.icon(for: self.pid)
    }
    
    var read: Int
    var write: Int
    
    init(pid: Int, name: String, read: Int, write: Int) {
        self.pid = pid
        self.name = name
        self.read = read
        self.write = write
        
        if let app = NSRunningApplication(processIdentifier: pid_t(pid)) {
            if let name = app.localizedName {
                self.name = name
            }
        }
    }
}

public class Disk: Module {
    private let popupView: Popup = Popup(.disk)
    private let settingsView: Settings = Settings(.disk)
    private let portalView: Portal = Portal(.disk, height: 120)
    private let notificationsView: Notifications = Notifications(.disk)
    private let previewView: Preview = Preview(.disk)
    
    private var capacityReader: CapacityReader?
    private var activityReader: ActivityReader?
    private var processReader: ProcessReader?
    private var smartReader: SMARTReader?
    
    private var selectedDisk: String {
        Store.shared.string(key: "\(ModuleType.disk.stringValue)_disk", defaultValue: "")
    }
    
    private var textValue: String {
        Store.shared.string(key: "\(self.name)_textWidgetValue", defaultValue: "$capacity.free/$capacity.total")
    }
    
    private var systemWidgetsUpdatesState: Bool {
        self.userDefaults?.bool(forKey: "systemWidgetsUpdates_state") ?? false
    }
    
    private var mainColor: NSColor {
        SColor.fromString(Store.shared.string(key: "\(self.name)_mainColor", defaultValue: SColor.secondBlue.key)).additional as! NSColor
    }
    
    public init() {
        super.init(
            moduleType: .disk,
            popup: self.popupView,
            settings: self.settingsView,
            portal: self.portalView,
            notifications: self.notificationsView,
            preview: self.previewView
        )
        guard self.available else { return }
        
        self.capacityReader = CapacityReader(.disk) { [weak self] value in
            if let value {
                self?.capacityCallback(value)
            }
        }
        self.activityReader = ActivityReader(.disk, history: true) { [weak self] value in
            if let value {
                self?.activityCallback(value)
            }
        }
        self.processReader = ProcessReader(.disk) { [weak self] value in
            if let list = value {
                self?.popupView.processCallback(list)
                self?.previewView.processCallback(list)
            }
        }
        self.smartReader = SMARTReader(.disk) { [weak self] value in
            if let value {
                self?.SMARTCallback(value)
            }
        }
        
        self.settingsView.selectedDiskHandler = { [weak self] in
            DispatchQueue.global(qos: .background).async {
                self?.capacityReader?.read()
            }
        }
        self.settingsView.callback = { [weak self] in
            DispatchQueue.global(qos: .background).async {
                self?.capacityReader?.read()
                self?.smartReader?.read()
            }
        }
        self.settingsView.setInterval = { [weak self] value in
            self?.capacityReader?.setInterval(value)
        }
        self.settingsView.setSMARTInterval = { [weak self] value in
            self?.smartReader?.setInterval(value)
        }
        self.settingsView.callbackWhenUpdateNumberOfProcesses = { [weak self] in
            self?.popupView.numberOfProcessesUpdated()
            self?.previewView.numberOfProcessesUpdated()
            DispatchQueue.global(qos: .background).async {
                self?.processReader?.read()
            }
        }
        
        self.setReaders([self.capacityReader, self.activityReader, self.processReader, self.smartReader])
    }
    
    private func capacityCallback(_ value: Disks) {
        guard self.enabled else { return }
        
        let selectedDisk = self.selectedDisk
        let mainDisk = value.first(where: { $0.mediaName == selectedDisk }) ?? value.first(where: { $0.root })
        DispatchQueue.main.async(execute: {
            self.popupView.capacityCallback(value, mainDiskID: mainDisk?.uuid)
            self.previewView.capacityCallback(value)
        })
        self.settingsView.setList(value)
        
        guard let d = mainDisk else {
            self.summaryCallback(nil)
            return
        }
        
        self.portalView.utilizationCallback(d)
        self.notificationsView.utilizationCallback(d.percentage)
        self.summaryCallback(d.size > 0 ? d.percentage : nil)
        
        self.menuBar.widgets.filter{ $0.isActive }.forEach { (w: SWidget) in
            switch w.item {
            case let widget as Mini: widget.setValue(d.percentage)
            case let widget as BarChart: widget.setValue([[ColorValue(d.percentage)]])
            case let widget as MemoryWidget:
                widget.setValue((DiskSize(d.free).getReadableMemory(), DiskSize(d.size - d.free).getReadableMemory()), usedPercentage: d.percentage)
            case let widget as PieChart:
                widget.setValue([
                    ColorValue(d.percentage, color: self.mainColor)
                ])
            case let widget as TextWidget:
                var text = "\(self.textValue)"
                let pairs = TextWidget.parseText(text)
                pairs.forEach { pair in
                    var replacement: String? = nil
                    
                    switch pair.key {
                    case "$capacity":
                        switch pair.value {
                        case "total": replacement = DiskSize(d.size).getReadableMemory()
                        case "used": replacement = DiskSize(d.size - d.free).getReadableMemory()
                        case "free": replacement = DiskSize(d.free).getReadableMemory()
                        default: return
                        }
                    case "$endurance":
                        let state = EnduranceMonitor.shared.snapshot()
                        guard d.root, state.current, let today = state.ledger.today() else {
                            replacement = "n/a"
                            break
                        }
                        switch pair.value {
                        case "read": replacement = EnduranceMonitor.gb(today.read)
                        case "written": replacement = EnduranceMonitor.gb(today.written)
                        case "budget": replacement = "\(EnduranceMonitor.budgetGB) GB"
                        case "average":
                            replacement = state.ledger.average(30).map { String(format: "%.1f GB", $0 / 1e9) } ?? "n/a"
                        case "delta":
                            if let mean = state.ledger.average(30), mean > 0 {
                                replacement = String(format: "%+.0f%%", (Double(today.written) / mean - 1) * 100)
                            } else { replacement = "n/a" }
                        case "percent": replacement = String(format: "%.0f%%", Double(today.written) / (Double(EnduranceMonitor.budgetGB) * 1_000_000_000) * 100)
                        default: return
                        }
                    case "$percentage":
                        var percentage: Int
                        if d.size == 0 {
                            percentage = 0
                        } else {
                            switch pair.value {
                            case "used": percentage = Int((Double(d.size - d.free) / Double(d.size)) * 100)
                            case "free": percentage = Int((Double(d.free) / Double(d.size)) * 100)
                            default: return
                            }
                        }
                        replacement = "\(percentage < 0 ? 0 : percentage)%"
                    default: return
                    }
                    
                    if let replacement {
                        let key = pair.value.isEmpty ? pair.key : "\(pair.key).\(pair.value)"
                        text = text.replacingOccurrences(of: key, with: replacement)
                    }
                }
                widget.setValue(text)
            default: break
            }
        }
        
        if self.systemWidgetsUpdatesState {
            SystemWidgetUpdates.shared.update(d, key: "Disk@CapacityReader", kinds: [Disk_entry.kind, "UnitedWidget"], defaults: self.userDefaults)
        }
    }
    
    private func activityCallback(_ value: Disks) {
        guard self.enabled else { return }
        
        DispatchQueue.main.async(execute: {
            self.popupView.activityCallback(value)
            self.previewView.activityCallback(value)
        })
        
        let selectedDisk = self.selectedDisk
        guard let d = value.first(where: { $0.mediaName == selectedDisk }) ?? value.first(where: { $0.root }) else {
            return
        }
        
        self.portalView.activityCallback(d)
        
        self.menuBar.widgets.filter{ $0.isActive }.forEach { (w: SWidget) in
            switch w.item {
            case let widget as SpeedWidget:
                widget.setValue(input: d.activity.read, output: d.activity.write)
            case let widget as NetworkChart:
                widget.setValue(upload: Double(d.activity.write), download: Double(d.activity.read))
                if self.capacityReader?.interval != 1 {
                    self.settingsView.setUpdateInterval(value: 1)
                }
            default: break
            }
        }
    }
    
    private func SMARTCallback(_ value: Disks) {
        guard self.enabled else { return }
        EnduranceMonitor.shared.update(value)
        
        DispatchQueue.main.async(execute: {
            self.popupView.smartCallback(value)
        })
        self.previewView.smartCallback(value)
    }
}


// MARK: - Startup SSD endurance (host I/O, not NAND writes)
internal struct EnduranceDay: Codable, Equatable {
    var read: Int64 = 0
    var written: Int64 = 0
    var partial: Bool = false
}

internal struct EnduranceLedger: Codable {
    struct Sample: Codable {
        let date: Date
        let read: Int64
        let written: Int64
    }

    var identity: String = ""
    var last: Sample?
    var days: [String: EnduranceDay] = [:]
    var unassigned = EnduranceDay()

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func sum(_ a: Int64, _ b: Int64) -> Int64 {
        let (result, overflow) = a.addingReportingOverflow(b)
        return overflow ? Int64.max : result
    }

    mutating func add(_ key: String, read: Int64, written: Int64, partial: Bool = false) {
        var day = days[key] ?? EnduranceDay()
        day.read = Self.sum(day.read, read)
        day.written = Self.sum(day.written, written)
        day.partial = day.partial || partial
        days[key] = day
    }

    @discardableResult
    mutating func observe(identity: String, read: Int64, written: Int64, at date: Date, calendar: Calendar = .current) -> Bool {
        guard !identity.isEmpty, read > 0, written > 0, read < Int64.max, written < Int64.max else { return false }
        if self.identity != identity {
            self = EnduranceLedger()
            self.identity = identity
        }
        let key = Self.key(date, calendar: calendar)
        let next = Sample(date: date, read: read, written: written)
        guard let previous = last else {
            last = next
            add(key, read: 0, written: 0, partial: true)
            return true
        }
        guard date > previous.date else { return false }
        last = next
        let oldKey = Self.key(previous.date, calendar: calendar)
        guard read >= previous.read, written >= previous.written else {
            add(key, read: 0, written: 0, partial: true)
            return true
        }
        let r = read - previous.read
        let w = written - previous.written
        if oldKey == key {
            add(key, read: r, written: w)
        } else if date.timeIntervalSince(previous.date) <= 300,
                  calendar.isDate(previous.date, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: date) ?? date) {
            // Only estimate a midnight split for a short, adjacent-day sampling interval.
            let fraction = max(0, min(1, calendar.startOfDay(for: date).timeIntervalSince(previous.date) / date.timeIntervalSince(previous.date)))
            let beforeR = Int64(exactly: (Double(r) * fraction).rounded(.down)) ?? r
            let beforeW = Int64(exactly: (Double(w) * fraction).rounded(.down)) ?? w
            add(oldKey, read: beforeR, written: beforeW)
            add(key, read: r - beforeR, written: w - beforeW)
        } else {
            // A long gap spanning midnight cannot be attributed to a particular day.
            unassigned.read = Self.sum(unassigned.read, r)
            unassigned.written = Self.sum(unassigned.written, w)
            add(oldKey, read: 0, written: 0, partial: true)
            add(key, read: 0, written: 0, partial: true)
        }
        if let cutoff = calendar.date(byAdding: .day, value: -365, to: date) {
            let minimum = Self.key(cutoff, calendar: calendar)
            days = days.filter { $0.key >= minimum }
        }
        return true
    }

    func today(at date: Date = Date()) -> EnduranceDay? {
        days[Self.key(date)]
    }

    func recent(_ count: Int, at date: Date = Date(), calendar: Calendar = .current) -> [(String, EnduranceDay?)] {
        (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: date) else { return nil }
            let key = Self.key(day, calendar: calendar)
            return (key, days[key])
        }
    }

    func total(_ count: Int, at date: Date = Date()) -> Int64 {
        recent(count, at: date).reduce(0) { Self.sum($0, $1.1?.written ?? 0) }
    }

    func average(_ count: Int, at date: Date = Date()) -> Double? {
        let today = Self.key(date)
        let complete = recent(count + 1, at: date).filter { $0.0 != today }.compactMap { $0.1 }.filter { !$0.partial }
        guard !complete.isEmpty else { return nil }
        return complete.reduce(0.0) { $0 + Double($1.written) } / Double(complete.count)
    }
}

internal final class EnduranceMonitor {
    static let shared = EnduranceMonitor()
    static let budgetKey = "Disk_enduranceBudgetGB"
    static var budgetGB: Int {
        max(1, Store.shared.int(key: budgetKey, defaultValue: 100))
    }
    static func gb(_ bytes: Int64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }

    private let lock = NSLock()
    private let url: URL?
    private var ledger: EnduranceLedger
    private var savedAt: Date?
    private var storageFailed = false
    private var current = false

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        url = support?.appendingPathComponent("Stats", isDirectory: true).appendingPathComponent("ssd-endurance-v1.json")
        if let url, let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(EnduranceLedger.self, from: data) {
            ledger = value
            savedAt = value.last?.date
        } else {
            ledger = EnduranceLedger()
        }
    }

    func update(_ disks: Disks) {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        // SMART counters belong to the physical drive, not an APFS volume. Use the startup volume once.
        guard let root = disks.first(where: { $0.root && !$0.removable }),
              let smart = root.smart, smart.availableSpare != nil else {
            current = false
            return
        }
        let identity = (disk_s.startupVolumeGroupID ?? root.uuid) + "|" + root.model
        let previous = ledger.last?.date
        let changedDrive = ledger.identity != identity
        current = ledger.observe(identity: identity, read: smart.totalRead, written: smart.totalWritten, at: now)
        guard current else { return }
        let crossedDay = previous.map { EnduranceLedger.key($0) != EnduranceLedger.key(now) } ?? true
        guard changedDrive || crossedDay || savedAt == nil || now.timeIntervalSince(savedAt ?? now) >= 300 else { return }
        guard let url else { storageFailed = true; return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil)
            try JSONEncoder().encode(ledger).write(to: url, options: .atomic)
            savedAt = now
            storageFailed = false
        } catch {
            storageFailed = true
        }
    }

    func snapshot() -> (ledger: EnduranceLedger, current: Bool, storageFailed: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let enabled = Store.shared.bool(key: "\(ModuleType.disk.stringValue)_SMART", defaultValue: true)
        let recent = ledger.last.map { Date().timeIntervalSince($0.date) < 600 } ?? false
        return (ledger, enabled && current && recent, storageFailed)
    }
}

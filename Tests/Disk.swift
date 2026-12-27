//
//  Disk.swift
//  Tests
//
//  Created by Serhiy Mytrovtsiy on 11/10/2026.
//  Using Swift 6.0.
//  Running on macOS 27.0.
//
//  Copyright © 2026 Serhiy Mytrovtsiy. All rights reserved.
//

import XCTest

@testable import Disk

class DiskTests: XCTestCase {
    func testDiskCounterValidation() {
        for value: Any? in [nil, "123", NSNumber(value: true), NSNumber(value: -1), NSNumber(value: 1.5), NSNumber(value: Double.nan), NSNumber(value: Double.infinity)] {
            let activity = ActivityReader.activity(value, previous: 0, elapsed: 1)
            XCTAssertNil(activity.bytes)
            XCTAssertEqual(activity.rate, 0)
        }
        XCTAssertEqual(ActivityReader.activity(NSNumber(value: UInt64.max), previous: nil, elapsed: 1).bytes, UInt64.max)
    }
    
    func testDiskRatesUseElapsedTimeAndAcceptZeroBaseline() {
        let first = ActivityReader.activity(NSNumber(value: 0), previous: nil, elapsed: 0)
        XCTAssertEqual(first.bytes, 0)
        let second = ActivityReader.activity(NSNumber(value: 5_000), previous: first.bytes, elapsed: 2.5)
        XCTAssertEqual(second.rate, 2_000)
        XCTAssertEqual(second.bytes, 5_000)
    }
    
    func testDiskIdleZeroIsValid() {
        let activity = ActivityReader.activity(NSNumber(value: 0), previous: 0, elapsed: 1)
        XCTAssertEqual(activity.rate, 0)
    }
    
    func testDiskCounterFailureRecoversIndependently() {
        let failed = ActivityReader.activity(nil, previous: 100, elapsed: 1)
        let write = ActivityReader.activity(NSNumber(value: 200), previous: 100, elapsed: 1)
        XCTAssertEqual(write.rate, 100)
        
        let recovering = ActivityReader.activity(NSNumber(value: 1_000), previous: failed.bytes, elapsed: 1)
        XCTAssertEqual(recovering.rate, 0)
        let recovered = ActivityReader.activity(NSNumber(value: 1_100), previous: recovering.bytes, elapsed: 1)
        XCTAssertEqual(recovered.rate, 100)
    }
    
    func testDiskCounterRegressionRebaselines() {
        let reset = ActivityReader.activity(NSNumber(value: 50), previous: 1_000, elapsed: 1)
        XCTAssertEqual(reset.rate, 0)
        let activity = ActivityReader.activity(NSNumber(value: 100), previous: reset.bytes, elapsed: 1)
        XCTAssertEqual(activity.rate, 50)
    }
    
    func testDiskInvalidElapsedTimeRebaselines() {
        for elapsed in [0, -1, Double.nan, Double.infinity] {
            let activity = ActivityReader.activity(NSNumber(value: 200), previous: 100, elapsed: elapsed)
            XCTAssertEqual(activity.bytes, 200)
            XCTAssertEqual(activity.rate, 0)
        }
    }
    
    func testDiskNewDriverStartsWithBaseline() {
        let activity = ActivityReader.activity(NSNumber(value: 10_000), previous: nil, elapsed: 1)
        XCTAssertEqual(activity.rate, 0)
    }
    
    func testDiskLargeCountersDoNotOverflow() {
        let read = ActivityReader.activity(NSNumber(value: UInt64.max), previous: UInt64.max - 100, elapsed: 0.000000001)
        let write = ActivityReader.activity(NSNumber(value: UInt64.max), previous: 0, elapsed: 0.000000001)
        XCTAssertEqual(read.rate, 100_000_000_000)
        XCTAssertEqual(write.rate, Int64.max)
    }
    
    func testDiskOldCachedDriveIgnoresRegistryHandle() throws {
        let data = try JSONEncoder().encode(drive(uuid: "volume", BSDName: "disk10s1"))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["parent"] = 123
        let decoded = try JSONDecoder().decode(drive.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.uuid, "volume")
        XCTAssertEqual(decoded.BSDName, "disk10s1")
    }
}


final class EnduranceTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    func testBaselineAndExactSameDayDelta() {
        var ledger = EnduranceLedger()
        XCTAssertTrue(ledger.observe(identity: "drive", read: 100, written: 100, at: date(1), calendar: calendar))
        XCTAssertTrue(ledger.observe(identity: "drive", read: 130, written: 150, at: date(1, 13), calendar: calendar))
        XCTAssertEqual(ledger.days["2026-01-01"], EnduranceDay(read: 30, written: 50, partial: true))
    }

    func testShortMidnightSplitConservesCounters() {
        var ledger = EnduranceLedger()
        ledger.observe(identity: "drive", read: 100, written: 100, at: date(1, 23, 59), calendar: calendar)
        ledger.observe(identity: "drive", read: 160, written: 200, at: date(2, 0, 1), calendar: calendar)
        XCTAssertEqual(ledger.days["2026-01-01"]?.written, 50)
        XCTAssertEqual(ledger.days["2026-01-02"]?.written, 50)
        XCTAssertEqual(ledger.days["2026-01-02"]?.read, 30)
        XCTAssertEqual(ledger.unassigned.written, 0)
    }

    func testLongCrossDayGapIsNotFabricated() {
        var ledger = EnduranceLedger()
        ledger.observe(identity: "drive", read: 100, written: 100, at: date(1), calendar: calendar)
        ledger.observe(identity: "drive", read: 200, written: 400, at: date(3), calendar: calendar)
        XCTAssertEqual(ledger.unassigned.written, 300)
        XCTAssertNil(ledger.days["2026-01-02"])
        XCTAssertEqual(ledger.days["2026-01-03"]?.partial, true)
    }

    func testCounterResetAndDriveReplacement() {
        var ledger = EnduranceLedger()
        ledger.observe(identity: "a", read: 100, written: 100, at: date(1), calendar: calendar)
        ledger.observe(identity: "a", read: 50, written: 50, at: date(1, 13), calendar: calendar)
        ledger.observe(identity: "a", read: 55, written: 80, at: date(1, 14), calendar: calendar)
        XCTAssertEqual(ledger.days["2026-01-01"]?.written, 30)
        ledger.observe(identity: "b", read: 1_000, written: 1_500, at: date(1, 15), calendar: calendar)
        XCTAssertEqual(ledger.days["2026-01-01"]?.written, 0)
    }

    func testPersistenceAndInvalidSamples() throws {
        var ledger = EnduranceLedger()
        ledger.observe(identity: "a", read: 100, written: 100, at: date(1), calendar: calendar)
        XCTAssertFalse(ledger.observe(identity: "a", read: -1, written: 100, at: date(1, 13), calendar: calendar))
        XCTAssertFalse(ledger.observe(identity: "a", read: Int64.max, written: 100, at: date(1, 13), calendar: calendar))
        var restored = try JSONDecoder().decode(EnduranceLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertTrue(restored.observe(identity: "a", read: 200, written: 300, at: date(1, 14), calendar: calendar))
        XCTAssertEqual(restored.days["2026-01-01"]?.written, 200)
    }

    func testRollingAverageUsesCompletePreviousDaysOnly() {
        let today = Date()
        let calendar = Calendar.current
        func key(_ offset: Int) -> String {
            EnduranceLedger.key(calendar.date(byAdding: .day, value: offset, to: today)!, calendar: calendar)
        }
        var ledger = EnduranceLedger()
        ledger.days[key(0)] = EnduranceDay(read: 100, written: 1000)
        ledger.days[key(-1)] = EnduranceDay(read: 100, written: 40)
        ledger.days[key(-2)] = EnduranceDay(read: 100, written: 60)
        ledger.days[key(-3)] = EnduranceDay(read: 100, written: 900, partial: true)
        XCTAssertEqual(ledger.average(30, at: today), 50)
        XCTAssertEqual(ledger.total(7, at: today), 2000)
        XCTAssertNil(ledger.average(30, at: calendar.date(byAdding: .day, value: -31, to: today)!))
    }

    func testRealisticLifetimeCountersAndClockRegression() {
        var ledger = EnduranceLedger()
        let oldRead: Int64 = 500_000_000_000_000
        let oldWritten: Int64 = 200_000_000_000_000
        XCTAssertTrue(ledger.observe(identity: "startup", read: oldRead, written: oldWritten, at: date(1), calendar: calendar))
        XCTAssertFalse(ledger.observe(identity: "startup", read: oldRead, written: oldWritten, at: date(1, 11), calendar: calendar))
        XCTAssertTrue(ledger.observe(identity: "startup", read: oldRead + 1_000_000_000, written: oldWritten + 2_000_000_000, at: date(1, 13), calendar: calendar))
        XCTAssertEqual(ledger.days["2026-01-01"]?.read, 1_000_000_000)
        XCTAssertEqual(ledger.days["2026-01-01"]?.written, 2_000_000_000)
    }
}

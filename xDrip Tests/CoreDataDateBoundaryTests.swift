//
//  CoreDataDateBoundaryTests.swift
//  xdripTests
//
//  Created by eduardopietre on 28/12/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import CoreData
import XCTest
@testable import xdrip

/// Regression tests for Core Data records exactly at the limit of a fetched date range.
///
/// The accessors rebuilt their limits as NSDate(timeIntervalSince1970: date.timeIntervalSince1970).
/// That moves about half of all dates by a fraction of a microsecond, in either direction, so a
/// record exactly at a limit was randomly in or out. Each test uses the dates that the round trip
/// moves in the direction that breaks its comparison, so it does not depend on luck.
@MainActor
final class CoreDataDateBoundaryTests: XCTestCase {
    /// the round trip moves this date later, which breaks ">=" and "<"
    private let movedLater = CoreDataDateBoundaryTests.date { $0 > $1 }
    /// the round trip moves this date earlier, which breaks "<=" and ">"
    private let movedEarlier = CoreDataDateBoundaryTests.date { $0 < $1 }

    private let core = CoreDataManager(inMemoryModelName: ConstantsCoreData.modelName)
    private var context: NSManagedObjectContext { core.mainManagedObjectContext }

    // MARK: - BG readings

    func testReadingSnapshotsExcludeAReadingAtTheStart() {
        addReading(at: movedEarlier)
        let snapshots = BgReadingsAccessor(coreDataManager: core).getLatestBgReadingSnapshots(limit: nil, fromDate: movedEarlier, forSensor: nil, ignoreRawData: true, ignoreCalculatedValue: true)
        XCTAssertEqual(snapshots.map(\.timeStamp), [])
    }

    func testReadingsExcludeAReadingAtEitherLimit() {
        let accessor = BgReadingsAccessor(coreDataManager: core)
        addReading(at: movedEarlier)
        XCTAssertEqual(accessor.getBgReadings(from: movedEarlier, to: nil, on: context).count, 0, "start only")
        XCTAssertEqual(accessor.getBgReadings(from: movedEarlier, to: after(movedEarlier), on: context).count, 0, "start of a range")
        context.reset()
        addReading(at: movedLater)
        XCTAssertEqual(accessor.getBgReadings(from: nil, to: movedLater, on: context).count, 0, "end only")
        XCTAssertEqual(accessor.getBgReadings(from: before(movedLater), to: movedLater, on: context).count, 0, "end of a range")
    }

    func testReadingTimestampsIncludeAReadingAtEitherLimit() {
        let accessor = BgReadingsAccessor(coreDataManager: core)
        addReading(at: movedLater)
        XCTAssertEqual(accessor.getReadingTimestamps(fromDate: movedLater, toDate: after(movedLater), forSensor: nil), [movedLater], "start")
        context.reset()
        addReading(at: movedEarlier)
        XCTAssertEqual(accessor.getReadingTimestamps(fromDate: before(movedEarlier), toDate: movedEarlier, forSensor: nil), [movedEarlier], "end")
    }

    func testTransmitterReadSuccessIncludesAReadingAtEitherLimit() {
        let accessor = BgReadingsAccessor(coreDataManager: core)
        addReading(at: movedLater)
        XCTAssertEqual(accessor.getTransmitterReadSuccess(fromDate: movedLater, toDate: nil, forSensor: nil).earliestTimestamp, movedLater, "start")
        context.reset()
        addReading(at: movedEarlier)
        XCTAssertEqual(accessor.getTransmitterReadSuccess(fromDate: nil, toDate: movedEarlier, forSensor: nil).latestTimestamp, movedEarlier, "end")
    }

    // MARK: - calibrations

    func testCalibrationsExcludeACalibrationAtEitherLimit() {
        let accessor = CalibrationsAccessor(coreDataManager: core)
        addCalibration(at: movedEarlier)
        XCTAssertEqual(accessor.getCalibrations(from: movedEarlier, to: nil, on: context).count, 0, "start only")
        XCTAssertEqual(accessor.getCalibrations(from: movedEarlier, to: after(movedEarlier), on: context).count, 0, "start of a range")
        context.reset()
        addCalibration(at: movedLater)
        XCTAssertEqual(accessor.getCalibrations(from: nil, to: movedLater, on: context).count, 0, "end only")
        XCTAssertEqual(accessor.getCalibrations(from: before(movedLater), to: movedLater, on: context).count, 0, "end of a range")
    }

    // MARK: - treatments

    func testTreatmentsIncludeATreatmentAtEitherLimit() {
        let accessor = TreatmentEntryAccessor(coreDataManager: core)
        addTreatment(at: movedLater)
        XCTAssertEqual(accessor.getTreatments(fromDate: movedLater, toDate: nil, on: context).count, 1, "start only")
        XCTAssertEqual(accessor.getTreatments(fromDate: movedLater, toDate: after(movedLater), on: context).count, 1, "start of a range")
        context.reset()
        addTreatment(at: movedEarlier)
        XCTAssertEqual(accessor.getTreatments(fromDate: nil, toDate: movedEarlier, on: context).count, 1, "end only")
        XCTAssertEqual(accessor.getTreatments(fromDate: before(movedEarlier), toDate: movedEarlier, on: context).count, 1, "end of a range")
    }

    // MARK: - BG adjustments

    func testAdjustmentAppliesToAReadingFromExactlyItsStart() {
        let accessor = BgAdjustmentsAccessor(coreDataManager: core)
        _ = accessor.createBgAdjustment(timeStamp: movedEarlier, applyFromTimeStamp: movedEarlier, slope: 1, intercept: 5, adjustmentShapeType: 0, isEnabled: true, isBasicAdjustment: true, enteredBgValue: nil, sourceCalculatedValue: nil, sourceDescription: nil, sourceContextIdentifier: "test", on: context)
        XCTAssertNotNil(accessor.latestApplicableBgAdjustment(forSourceContextIdentifier: "test", readingTimeStamp: movedEarlier, on: context))
    }

    // MARK: - helpers

    /// - parameters:
    ///     - isMoved: compares the date after the round trip with the original date
    private nonisolated static func date(where isMoved: (Date, Date) -> Bool) -> Date {
        var date = Date(timeIntervalSinceReferenceDate: 800_000_000.123_456_7)
        while !isMoved(NSDate(timeIntervalSince1970: date.timeIntervalSince1970) as Date, date) {
            date = date.addingTimeInterval(0.000_001_3)
        }
        return date
    }

    private func before(_ date: Date) -> Date { date.addingTimeInterval(-3600) }
    private func after(_ date: Date) -> Date { date.addingTimeInterval(3600) }

    private func addReading(at date: Date) {
        _ = BgReading(timeStamp: date, sensor: nil, calibration: nil, rawData: 100, deviceName: nil, nsManagedObjectContext: context)
    }

    private func addCalibration(at date: Date) {
        let sensor = Sensor(startDate: before(date), nsManagedObjectContext: context)
        _ = Calibration(timeStamp: date, sensor: sensor, bg: 100, rawValue: 0, adjustedRawValue: 0, sensorConfidence: 0, rawTimeStamp: date, slope: 1, intercept: 0, distanceFromEstimate: 0, estimateRawAtTimeOfCalibration: 0, slopeConfidence: 0, deviceName: nil, nsManagedObjectContext: context)
    }

    private func addTreatment(at date: Date) {
        _ = TreatmentEntry(date: date, value: 1, treatmentType: .Insulin, nightscoutEventType: nil, enteredBy: nil, nsManagedObjectContext: context)
    }
}

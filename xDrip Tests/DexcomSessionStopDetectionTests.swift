//
//  DexcomSessionStopDetectionTests.swift
//  xdripTests
//
//  Created by eduardopietre on 23/11/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import CoreBluetooth
import XCTest
@testable import xdrip

/// Regression tests for sensor stops detected from a Dexcom G5/G6/ONE transmitter.
///
/// Issue #775: a session started 10 seconds after stopping the previous one was stopped by the app
/// 68 seconds later. Start and stop are sent at the next connection, and until the transmitter
/// has processed the start it still reports the previous session as stopped. That state was taken
/// as a new sensor stop, which stopped the session the user had just started (and pre-snoozed the
/// missed reading alert with it).
final class DexcomSessionStopDetectionTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_792_105_000)
    private let recorder = DexcomCoverageRecorder()
    private let peripheralObject = NSObject()

    // MARK: - pending session start (#775)

    func testStoppedStateRightAfterTheUserStartsASessionDoesNotStopIt() {
        XCTAssertFalse(DexcomSessionStopDetectionPolicy.reportsSensorStop(algorithmStatus: .SessionStopped, sessionStartRequestedAt: now.addingTimeInterval(-58), now: now))
    }

    func testStoppedStateLongAfterTheStartWasRequestedStopsTheSession() {
        let requested = now.addingTimeInterval(-DexcomSessionStopDetectionPolicy.sessionStartGracePeriod - 1)
        XCTAssertTrue(DexcomSessionStopDetectionPolicy.reportsSensorStop(algorithmStatus: .SessionStopped, sessionStartRequestedAt: requested, now: now))
    }

    /// The start is only sent at the next connection, which can be long after the user requested it
    /// when the transmitter is out of reach. The grace period must not have run out by then.
    func testStoppedStateRightAfterALateSentStartDoesNotStopTheSession() {
        let transmitter = makeTransmitter()
        var clock = now
        transmitter.now = { clock }
        discoverWriteControl(of: transmitter)

        transmitter.startSensor(sensorCode: "5915", startDate: Date())
        clock += DexcomSessionStopDetectionPolicy.sessionStartGracePeriod + 60
        receive(transmitterTime, on: transmitter) // the connection that sends the start
        receive(sessionStopped, on: transmitter)
        drainMain()

        XCTAssertEqual(recorder.stopCount, 0)
    }

    /// Once the user stops the sensor, a stopped state is that stop, not one of the previous session.
    func testStoppedStateAfterTheUserStopsAJustStartedSessionStopsIt() {
        let transmitter = makeTransmitter()

        transmitter.startSensor(sensorCode: "5915", startDate: Date())
        transmitter.stopSensor(stopDate: Date())
        receive(sessionStopped, on: transmitter)
        drainMain()

        XCTAssertEqual(recorder.stopCount, 1)
    }

    // MARK: - no pending start

    func testStoppedStateWithoutPendingStartStopsTheSession() {
        XCTAssertTrue(DexcomSessionStopDetectionPolicy.reportsSensorStop(algorithmStatus: .SessionStopped, sessionStartRequestedAt: nil, now: now))
    }

    func testOtherStatesNeverStopTheSession() {
        for status in [DexcomAlgorithmState.okay, .needsCalibration, .SensorWarmup] {
            XCTAssertFalse(DexcomSessionStopDetectionPolicy.reportsSensorStop(algorithmStatus: status, sessionStartRequestedAt: nil, now: now))
        }
    }

    // MARK: - helpers

    private let writeControl = "F8083534-849E-531C-C594-30F1F86A4EA5"
    private let transmitterTime = Data([0x25, 0x00, 0x40, 0x0D, 0x03, 0x00, 0xF0, 0x49, 0x02, 0x00])
    private let sessionStopped = Data([0x31, 0x00] + Array(repeating: 0, count: 8) + [0x00, 0x00, 0x01, 0x00])

    private func makeTransmitter() -> CGMG5Transmitter {
        let defaults = DexcomCoverageDefaultsSnapshot()
        let transmitter = CGMG5Transmitter(address: nil, name: nil, transmitterID: "8GCOV1", bluetoothTransmitterDelegate: recorder,
                                           cGMG5TransmitterDelegate: recorder, cGMTransmitterDelegate: recorder,
                                           transmitterStartDate: Date().addingTimeInterval(-200_000), sensorStartDate: Date().addingTimeInterval(-150_000),
                                           activeSensorStartDate: nil, calibrationToSendToTransmitter: nil, firmware: "1.6.5.25",
                                           batteryLastReadDate: Date(), webOOPEnabled: nil, useOtherApp: false, isAnubis: false, bluetoothSlot: .mobileApp)
        addTeardownBlock {
            transmitter.prepareForRelease()
            defaults.restore()
        }
        return transmitter
    }

    private func discoverWriteControl(of transmitter: CGMG5Transmitter) {
        let service = CBMutableService(type: CBUUID(string: "F8083532-849E-531C-C594-30F1F86A4EA5"), primary: true)
        service.characteristics = [DexcomCoverageFakeCharacteristic(uuid: writeControl, notifying: true)]
        transmitter.peripheral(dexcomCoveragePeripheral(peripheralObject), didDiscoverCharacteristicsFor: service, error: nil)
    }

    private func receive(_ value: Data, on transmitter: CGMG5Transmitter) {
        let characteristic = DexcomCoverageFakeCharacteristic(uuid: writeControl, value: value)
        transmitter.peripheral(dexcomCoveragePeripheral(peripheralObject), didUpdateValueFor: characteristic, error: nil)
    }
}

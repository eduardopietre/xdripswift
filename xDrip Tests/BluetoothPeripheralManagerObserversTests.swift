//
//  BluetoothPeripheralManagerObserversTests.swift
//  xdripTests
//
//  Created by eduardopietre on 28/12/26.
//  Copyright © 2026 Johan Degraeve. All rights reserved.
//

import XCTest
@testable import xdrip

/// Regression test for the settings observers of the Bluetooth peripheral manager.
///
/// UserDefaults does not retain its observers. A manager released while still registered would be
/// sent change notifications after it is gone, which can crash the app.
final class BluetoothPeripheralManagerObserversTests: XCTestCase {

    func testReleasedManagerNoLongerObservesTheSettings() throws {
        let defaults = try XCTUnwrap(ObserverRecordingDefaults(suiteName: "BluetoothPeripheralManagerObserversTests"))
        let delegate = DexcomCoverageRecorder()
        var manager: BluetoothPeripheralManager? = BluetoothPeripheralManager(
            coreDataManager: CoreDataManager(inMemoryModelName: ConstantsCoreData.modelName), cgmTransmitterDelegate: delegate,
            observedDefaults: defaults, messageHandler: { _, _ in }, heartBeatFunction: nil, cgmTransmitterInfoChanged: {})
        XCTAssertEqual(defaults.observedKeyPaths.count, 3)

        weak var releasedManager = manager
        manager = nil

        XCTAssertNil(releasedManager)
        XCTAssertEqual(defaults.observedKeyPaths, [])
    }
}

/// Records who observes it without registering anything, so a leaked observer cannot crash the tests.
private final class ObserverRecordingDefaults: UserDefaults {
    private(set) var observedKeyPaths = [String]()

    override func addObserver(_ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions = [], context: UnsafeMutableRawPointer?) {
        observedKeyPaths.append(keyPath)
    }

    override func removeObserver(_ observer: NSObject, forKeyPath keyPath: String) {
        observedKeyPaths.removeAll { $0 == keyPath }
    }
}

import XCTest
@testable import ScarlettCore

final class DeviceProfileNamesTests: XCTestCase {
    func testLegacyOutputNamesKeepTheirWValuesOn8i6Layout() {
        let cases: [(String, UInt16)] = [
            ("mon-l", 0), ("monitor-l", 0), ("monl", 0), ("mon-r", 1), ("monr", 1), ("monitor-r", 1),
            ("ph-l", 2), ("phones-l", 2), ("phl", 2), ("ph-r", 3), ("phr", 3), ("phones-r", 3),
            ("spdif-l", 4), ("S/PDIF L", 4), ("spdif-r", 5),
        ]
        for p in [DeviceProfile.scarlett8i6, .scarlett6i6, .scarlett18i6] {
            for (name, w) in cases {
                XCTAssertEqual(p.output(named: name)?.wValue, w, "\(name) on \(p.displayName)")
            }
        }
    }

    func testSpdifNameMeansSpdifOnEveryModel() {
        for p in DeviceProfile.all {
            XCTAssertEqual(p.output(named: "spdif-l")?.displayName, "S/PDIF L", p.displayName)
        }
        XCTAssertEqual(DeviceProfile.scarlett18i8.output(named: "spdif-l")?.wValue, 6)
        XCTAssertEqual(DeviceProfile.scarlett18i20.output(named: "spdif-l")?.wValue, 0x0a)
    }

    func testAmbiguousPhonesNamesAreRefused() {
        for p in [DeviceProfile.scarlett18i8, .scarlett18i20] {
            for n in ["phones-l", "ph-l", "phones-r"] {
                XCTAssertNil(p.output(named: n), "\(n) on \(p.displayName)")
            }
        }
    }

    func test18i8PhonesPairs() {
        let p = DeviceProfile.scarlett18i8
        XCTAssertEqual(p.output(named: "phones-1-l")?.wValue, 2)
        XCTAssertEqual(p.output(named: "ph-2-r")?.wValue, 5)
    }

    func test18i20PhonesAliasesPointAtHeadphoneTaps() {
        let p = DeviceProfile.scarlett18i20
        XCTAssertEqual(p.output(named: "phones-1-l")?.wValue, 6)
        XCTAssertEqual(p.output(named: "phones-2-r")?.wValue, 9)
        XCTAssertEqual(p.output(named: "line-out-7")?.wValue, 6)
        XCTAssertEqual(p.output(named: "line-out-5")?.wValue, 4)
        XCTAssertEqual(p.output(named: "adat-1")?.wValue, 0x0c)
        for out in p.physicalOutputs {
            if out.wValue <= 5 || out.wValue >= 0x0a {
                XCTAssertNil(p.cliAlias(for: out), out.displayName)
            }
        }
        XCTAssertNil(p.output(named: "line-3-4-l"))
    }

    func testEveryOutputResolvesByItsOwnNamesAndNamesAreUnique() {
        for p in DeviceProfile.all {
            var keys: [String] = []
            for out in p.physicalOutputs {
                let name = DeviceProfile.cliName(out.displayName)
                XCTAssertEqual(p.output(named: name), out, "\(name) on \(p.displayName)")
                keys.append(DeviceProfile.outputKey(name))
                if let alias = p.cliAlias(for: out) {
                    XCTAssertEqual(p.output(named: alias), out, "\(alias) on \(p.displayName)")
                    keys.append(DeviceProfile.outputKey(alias))
                }
            }
            XCTAssertEqual(Set(keys).count, keys.count, "duplicate output key on \(p.displayName)")
        }
    }

    func testRawNumbersAreNotOutputNames() {
        for p in DeviceProfile.all {
            XCTAssertNil(p.output(named: "4"), p.displayName)
        }
    }

    func testEverySourceResolvesByItsOwnName() {
        for p in DeviceProfile.all {
            for d in p.sources {
                XCTAssertEqual(p.source(named: DeviceProfile.cliName(d.displayName))?.byte, d.byte,
                               "\(d.displayName) on \(p.displayName)")
            }
        }
    }

    func testLegacy8i6SourceNamesKeepTheirBytes() {
        let p = DeviceProfile.scarlett8i6
        let cases: [(String, UInt8)] = [
            ("off", 0xff), ("daw1", 0x00), ("daw6", 0x05),
            ("an1", 0x0c), ("analog1", 0x0c), ("an4", 0x0f),
            ("spdif1", 0x12), ("spdif2", 0x13), ("m1", 0x14), ("m6", 0x19),
        ]
        for (name, b) in cases {
            XCTAssertEqual(p.source(named: name)?.byte, b, name)
        }
    }

    func testExtendedSourcesOnlyWhereTheModelHasThem() {
        let p = DeviceProfile.scarlett8i6
        for n in ["daw7", "analog5", "adat1", "m7"] {
            XCTAssertNil(p.source(named: n), n)
        }
        let q = DeviceProfile.scarlett18i20
        XCTAssertEqual(q.source(named: "daw20")?.byte, 0x13)
        XCTAssertEqual(q.source(named: "analog8")?.byte, 0x1b)
        XCTAssertEqual(q.source(named: "adat1")?.byte, 0x1e)
        XCTAssertEqual(q.source(named: "m8")?.byte, 0x2d)
    }

    func testMatrixChannelSourcesExcludeMixBuses() {
        let p = DeviceProfile.scarlett8i6
        XCTAssertNil(p.source(named: "m1", in: p.matrixChannelSources))
    }

    func testResolvedSourcesMapToEnumsWithTheSameWireByte() {
        for p in DeviceProfile.all {
            for d in p.sources {
                let name = DeviceProfile.cliName(d.displayName)
                guard let r = p.source(named: name), let bus = MixBus.fromDisplayName(r.displayName) else {
                    XCTFail("\(name) does not map to MixBus on \(p.displayName)")
                    continue
                }
                XCTAssertEqual(p.supportedWireByte(for: bus), d.byte, "\(name) on \(p.displayName)")
            }
            for d in p.matrixChannelSources {
                let name = DeviceProfile.cliName(d.displayName)
                guard let r = p.source(named: name, in: p.matrixChannelSources),
                      let src = SignalSource.fromDisplayName(r.displayName) else {
                    XCTFail("\(name) does not map to SignalSource on \(p.displayName)")
                    continue
                }
                XCTAssertEqual(p.supportedWireByte(for: src), d.byte, "\(name) on \(p.displayName)")
            }
            for n in 1...p.mixBusCount {
                XCTAssertNotNil(p.source(named: "m\(n)", in: p.mixBusSources), "m\(n) on \(p.displayName)")
            }
            XCTAssertNil(p.source(named: "m\(p.mixBusCount + 1)", in: p.mixBusSources), p.displayName)
        }
    }

    func testSourceNamesAreUniquePerProfile() {
        for p in DeviceProfile.all {
            XCTAssertEqual(Set(p.sources.map { DeviceProfile.sourceKey($0.displayName) }).count,
                           p.sources.count, p.displayName)
        }
    }
}

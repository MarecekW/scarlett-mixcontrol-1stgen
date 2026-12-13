import Foundation
import ScarlettCore

// MARK: - Pretty-print helpers

func fmtDb(_ d: Double) -> String {
    d == -.infinity ? "  -inf" : String(format: "%6.1f", d)
}

func printPeaks(_ p: PeakReading) {
    // 8i6: analog inputs 1..6 (idx 0..5) + S/PDIF 1..2 (idx 8..9 in the 18i6 layout).
    // The 18i6's analog inputs 7/8 (idx 6,7) and ADAT (idx 10..17) read as zero on the 8i6.
    let analog = p.inputs[0..<6].map(fmtDb).joined(separator: " ")
    let spdif  = p.inputs[8..<10].map(fmtDb).joined(separator: " ")
    let daw    = p.daw.map(fmtDb).joined(separator: " ")
    let mix    = p.mixer.map(fmtDb).joined(separator: " ")
    print("  in 1..6:   \(analog)")
    print("  spdif L/R: \(spdif)")
    print("  daw 1..6:  \(daw)")
    print("  mix M1..8: \(mix)")
}

// MARK: - Argument parsing helpers

enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    var description: String { switch self { case .usage(let s): return s } }
}

func need(_ args: [String], _ i: Int, _ what: String) throws -> String {
    guard i < args.count else { throw CLIError.usage("missing \(what)") }
    return args[i]
}

func parseDouble(_ s: String, _ what: String) throws -> Double {
    guard let v = Double(s) else { throw CLIError.usage("\(what): expected number, got '\(s)'") }
    return v
}

func parseInt(_ s: String, _ what: String) throws -> Int {
    guard let v = Int(s) else { throw CLIError.usage("\(what): expected integer, got '\(s)'") }
    return v
}

func resolveOutput(_ s: String, _ p: DeviceProfile) throws -> PhysicalOutput {
    guard let out = p.output(named: s) else {
        throw CLIError.usage("unknown output '\(s)' on \(p.displayName). Outputs: \(p.outputNameList())")
    }
    return out
}

func outputLabel(_ o: PhysicalOutput, _ p: DeviceProfile) -> String {
    p.cliAlias(for: o).map { "\(o.displayName) (\($0))" } ?? o.displayName
}

enum GainTarget {
    case master
    case output(PhysicalOutput)
}

func resolveGainTarget(_ s: String, _ p: DeviceProfile) throws -> GainTarget {
    if s.lowercased() == "master" { return .master }
    let out = try resolveOutput(s, p)
    guard p.hasGainStage(wValue: out.wValue) else {
        let withStage = p.physicalOutputs.filter { p.hasGainStage(wValue: $0.wValue) }
        throw CLIError.usage("\(out.displayName) has no working gain stage on \(p.displayName) " +
            "(digital outputs are fixed-level). Use: master \(p.outputNameList(withStage))")
    }
    return .output(out)
}

func resolveRouteSource(_ s: String, _ p: DeviceProfile) throws -> MixBus {
    guard let d = p.source(named: s), let bus = MixBus.fromDisplayName(d.displayName) else {
        throw CLIError.usage("unknown source '\(s)' on \(p.displayName). Sources: \(p.sourceNameList())")
    }
    return bus
}

func resolveMatrixSource(_ s: String, _ p: DeviceProfile) throws -> SignalSource {
    guard let d = p.source(named: s, in: p.matrixChannelSources),
          let src = SignalSource.fromDisplayName(d.displayName) else {
        throw CLIError.usage("unknown source '\(s)' on \(p.displayName). Sources: \(p.sourceNameList(p.matrixChannelSources))")
    }
    return src
}

func resolveMatrixBus(_ s: String, _ p: DeviceProfile) throws -> MixBus {
    guard let d = p.source(named: s, in: p.mixBusSources), let bus = MixBus.fromDisplayName(d.displayName) else {
        throw CLIError.usage("unknown mix bus '\(s)' on \(p.displayName). Buses: m1 … m\(p.mixBusCount)")
    }
    return bus
}

func requireSwitch(_ ch: Int, _ chans: [Int], _ kind: String, _ p: DeviceProfile) throws {
    guard !chans.isEmpty else { throw CLIError.usage("\(p.displayName) has no \(kind) switch") }
    guard chans.contains(ch) else {
        throw CLIError.usage("\(p.displayName) has a \(kind) switch on input(s) " +
            "\(chans.map(String.init).joined(separator: ", ")) only")
    }
}

// MARK: - Commands

let usage = """
usage: scarlett-cli <command> [args]

Output, source and mix-bus names come from the connected model; `info`
lists them. A name the model does not have is refused. Short forms:
mon-/ph- for monitor-/phones-, anN for analogN, mN for mix-mN.

  info
      Device info (firmware, serial) and this model's output/source names.

  state
      Read back what the device reports. Routing reads are unreliable.

  meters [--watch]
      Read input/DAW/mixer peak meters once, or poll every 50ms.

  probe-capture
      Read-only: print what the hardware answers when asked which source feeds
      each USB capture channel.

  set-impedance <input> <line|inst>
      Line/instrument impedance, on inputs that have the switch.

  set-pad <input> <on|off>
  get-pad <input>
      -10dB pad, on inputs that have the switch (18i8: 1-4).

  set-hilogain <input> <hi|lo>
      Hi/lo gain switch, on inputs that have it (8i6: 3-4).

  set-clock <internal|spdif|adat>
      Clock source.

  set-rate <44100|48000|88200|96000>
      Sample rate. Caution: glitches active audio streams.

  set-mute <master|output> <on|off>
      Mute/unmute master or an analogue output (e.g. monitor-l, phones-l).

  set-att <master|output> <db>
      Attenuation, db <= 0. Master or an analogue output.

  set-route <output> <source>
      Route a physical output (e.g. monitor-l, spdif-l) to a source
      (e.g. daw1, analog1, spdif1, adat1, m1, off).

  set-mixsrc <chan 0..17> <source>
      Feed a matrix-mixer input channel (any source except mN).

  set-mixgain <chan 0..17> <m1..mN> <db>
      Matrix-mixer per-cell gain. -128 <= db <= +6.

  monitor-hw [--watch]
      Read the hardware monitor section (18i20 knob + DIM/MUTE buttons),
      once or continuously. Shows raw bytes — press the front-panel
      buttons while watching to see which byte tracks which control.

  probe-output <wValue|all>
      SET→GET roundtrip on a physical output's attenuation + mute stage
      (stage index = route wValue + 1). Restores prior values. Use this to
      verify which outputs have a real gain stage on your device.

  save
      Persist current settings to device flash. Survives power cycle.
"""

func main() throws {
    let raw = CommandLine.arguments
    if raw.count < 2 || ["-h", "--help", "help"].contains(raw[1]) {
        print(usage)
        exit(raw.count < 2 ? 2 : 0)
    }
    let cmd = raw[1]
    let args = Array(raw.dropFirst(2))

    let dev = try ScarlettDevice()

    switch cmd {
    case "state":
        // Probe all GET_CUR reads to see what the device reports.
        func tryRead<T>(_ label: String, _ block: () throws -> T) -> String {
            do { return "\(try block())" } catch { return "ERR (\(error))" }
        }
        print("Clock source:  \(tryRead("clock") { try dev.getClockSource() })")
        print("Sample rate:   \(tryRead("rate")  { try dev.getSampleRate() }) Hz")
        print()
        let p = dev.profile
        for ch in p.impedanceChannels {
            print("Impedance ch\(ch): \(tryRead("imp") { try dev.getImpedance(channel: ch - 1) })")
        }
        for ch in p.padChannels {
            print("Pad ch\(ch):       \(tryRead("pad") { try dev.getPad(channel: ch - 1) ? "on (-10dB)" : "off" })")
        }
        for ch in p.hiLoChannels {
            print("Hi/Lo ch\(ch):     \(tryRead("hl") { try dev.getHiLoGain(channel: ch) ? "Hi" : "Lo" })")
        }
        print()
        let gainOutputs = p.physicalOutputs.filter { p.hasGainStage(wValue: $0.wValue) }
        let gainLabelWidth = max(14, (["Master"] + gainOutputs.map { outputLabel($0, p) })
            .map { $0.count + 1 }.max()! + 2)
        func printGain(_ label: String, mute: () throws -> Bool, att: () throws -> Double) {
            let m = tryRead("mute") { try mute() ? "MUTED" : "unmuted" }
            let a = tryRead("att")  { String(format: "%.1f dB", try att()) }
            print("\("\(label):".padding(toLength: gainLabelWidth, withPad: " ", startingAt: 0))  \(m)  att=\(a)")
        }
        printGain("Master", mute: { try dev.getMute(.master) }, att: { try dev.getAttenuation(.master) })
        for out in gainOutputs {
            printGain(outputLabel(out, p),
                      mute: { try dev.getOutputMute(outputWValue: out.wValue) },
                      att: { try dev.getOutputAttenuation(outputWValue: out.wValue) })
        }
        print()
        print("Output routes (GET is unreliable: the 8i6 returns 00 00, decoded as DAW 1):")
        for out in p.physicalOutputs {
            let raw = (try? dev.controlIn(cmd: 0x01, value: out.wValue, index: 0x3300, length: 2)) ?? []
            let rawHex = raw.map { String(format: "%02x", $0) }.joined(separator: " ")
            let src = tryRead("route") { try dev.getRouteSource(wValue: out.wValue) }
            print("\(out.displayName.padding(toLength: 14, withPad: " ", startingAt: 0))  ← \(src)   [raw: \(rawHex)]")
        }
        print()
        print("Matrix mixer sources (channels 0..\(p.matrixInputCount - 1)):")
        for ch in 0..<p.matrixInputCount {
            let raw = (try? dev.controlIn(cmd: 0x01, value: 0x0600 + UInt16(ch), index: 0x3200, length: 2)) ?? []
            let rawHex = raw.map { String(format: "%02x", $0) }.joined(separator: " ")
            let src = tryRead("msrc") { try dev.getMixerSource(channel: ch) }
            print("  ch\(String(format: "%2d", ch))  ← \(src)   [raw: \(rawHex)]")
        }
        print()
        print("Matrix mixer gains, channel 0 → M1..M\(dev.profile.mixBusCount):")
        for bus in dev.profile.matrixOutputBuses {
            guard let idx = bus.matrixIndex else { continue }
            let mtx = UInt16(0 << 3) + UInt16(idx)
            let raw = (try? dev.controlIn(cmd: 0x01, value: 0x0100 + mtx, index: 0x3c00, length: 2)) ?? []
            let rawHex = raw.map { String(format: "%02x", $0) }.joined(separator: " ")
            let g = tryRead("mgain") { String(format: "%.1f dB", try dev.getMixerGain(channel: 0, bus: bus)) }
            print("  \(bus)  \(g)   [raw: \(rawHex)]")
        }

    case "probe-capture":
        // Read-only.  Does the hardware report which source feeds each USB
        // capture channel?  Output routing is known to answer 00 00 whatever
        // is set, so those reads are printed beside it.
        print("\(dev.profile.displayName)")
        func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }
        print("capture channel -> bytes (wValue = channel, wIndex 0x3400)")
        for channel in 0..<(dev.profile.captureChannelCount + dev.profile.loopbackChannelCount) {
            let reply = try? dev.controlIn(cmd: 0x01, value: UInt16(channel), index: 0x3400, length: 2)
            print(String(format: "  capture %2d: %@", channel + 1, reply.map(hex) ?? "(no reply)"))
        }
        print("output routing for comparison (wIndex 0x3300)")
        for output in dev.profile.physicalOutputs.prefix(6) {
            let reply = try? dev.controlIn(cmd: 0x01, value: output.wValue, index: 0x3300, length: 2)
            print(String(format: "  %@: %@", output.displayName, reply.map(hex) ?? "(no reply)"))
        }

    case "info":
        let fw = dev.firmwareBCD().map { bcd -> String in
            let hi = (bcd >> 8) & 0xff
            let lo = bcd & 0xff
            let major = (hi >> 4) * 10 + (hi & 0xf)
            let minor = (lo >> 4) * 10 + (lo & 0xf)
            return String(format: "v%d.%02d", major, minor)
        } ?? "?"
        let sn = dev.serialNumber() ?? "?"
        print("\(dev.profile.displayName) (VID 0x1235 / PID 0x\(String(format: "%04x", dev.profile.productID)))")
        print("  firmware: \(fw)")
        print("  serial:   \(sn)")
        let p = dev.profile
        print("  outputs:  \(p.outputNameList())")
        print("  sources:  \(p.sourceNameList())")

    case "meters":
        let watch = args.contains("--watch")
        if watch {
            print("Polling peaks every 50ms — Ctrl-C to stop.\n")
            while true {
                let p = try dev.readPeaks()
                print("\u{001B}[2J\u{001B}[H", terminator: "")  // clear + home
                printPeaks(p)
                fflush(stdout)
                usleep(50_000)
            }
        } else {
            printPeaks(try dev.readPeaks())
        }

    case "set-impedance":
        let ch = try parseInt(need(args, 0, "channel"), "channel")
        try requireSwitch(ch, dev.profile.impedanceChannels, "impedance", dev.profile)
        let mode = try need(args, 1, "mode").lowercased()
        let imp: Impedance
        switch mode {
        case "line":  imp = .line
        case "inst", "instrument": imp = .instrument
        default: throw CLIError.usage("mode must be 'line' or 'inst'")
        }
        try dev.setImpedance(channel: ch - 1, mode: imp)
        print("✓ ch\(ch) impedance → \(mode)")

    case "set-pad":
        let ch = try parseInt(need(args, 0, "channel"), "channel")
        try requireSwitch(ch, dev.profile.padChannels, "pad", dev.profile)
        let state = try need(args, 1, "on|off").lowercased()
        let on: Bool
        switch state {
        case "on":  on = true
        case "off": on = false
        default: throw CLIError.usage("state must be 'on' or 'off'")
        }
        try dev.setPad(channel: ch - 1, on: on)
        print("✓ ch\(ch) pad → \(state)")

    case "get-pad":
        let ch = try parseInt(need(args, 0, "channel"), "channel")
        try requireSwitch(ch, dev.profile.padChannels, "pad", dev.profile)
        let on = try dev.getPad(channel: ch - 1)
        print("ch\(ch) pad: \(on ? "on (-10dB)" : "off (0dB)")")

    case "set-hilogain":
        let ch = try parseInt(need(args, 0, "channel"), "channel")
        try requireSwitch(ch, dev.profile.hiLoChannels, "hi/lo", dev.profile)
        let g = try need(args, 1, "hi|lo").lowercased()
        let hi: Bool
        switch g {
        case "hi": hi = true
        case "lo": hi = false
        default: throw CLIError.usage("expect 'hi' or 'lo'")
        }
        try dev.setHiLoGain(channel: ch, hi: hi)
        print("✓ ch\(ch) gain → \(g)")

    case "set-clock":
        let s = try need(args, 0, "source").lowercased()
        let src: ClockSource
        switch s {
        case "internal", "int": src = .internalClock
        case "spdif":           src = .spdif
        case "adat":
            guard dev.profile.sources.contains(where: { $0.displayName.hasPrefix("ADAT") }) else {
                throw CLIError.usage("\(dev.profile.displayName) has no ADAT input")
            }
            src = .adat
        default: throw CLIError.usage("expect internal|spdif|adat")
        }
        try dev.setClockSource(src)
        print("✓ clock → \(s)")

    case "set-rate":
        let hz = try parseInt(need(args, 0, "rate"), "rate")
        try dev.setSampleRate(UInt32(hz))
        print("✓ sample rate → \(hz) Hz")

    case "set-mute":
        let target = try resolveGainTarget(try need(args, 0, "output"), dev.profile)
        let on = try need(args, 1, "on|off").lowercased() == "on"
        switch target {
        case .master:
            try dev.setMute(.master, muted: on)
            print("✓ Master → \(on ? "muted" : "unmuted")")
        case .output(let out):
            try dev.setOutputMute(outputWValue: out.wValue, muted: on)
            print("✓ \(outputLabel(out, dev.profile)) → \(on ? "muted" : "unmuted")")
        }

    case "set-att":
        let target = try resolveGainTarget(try need(args, 0, "output"), dev.profile)
        let db  = try parseDouble(try need(args, 1, "db"), "db")
        switch target {
        case .master:
            try dev.setAttenuation(.master, db: db)
            print("✓ Master → \(db) dB")
        case .output(let out):
            try dev.setOutputAttenuation(outputWValue: out.wValue, db: db)
            print("✓ \(outputLabel(out, dev.profile)) → \(db) dB")
        }

    case "set-route":
        let out = try resolveOutput(try need(args, 0, "output"), dev.profile)
        let src = try resolveRouteSource(try need(args, 1, "source"), dev.profile)
        try dev.setRouteSource(wValue: out.wValue, from: src)
        print("✓ \(outputLabel(out, dev.profile)) ← \(src.displayName)")

    case "set-mixsrc":
        let ch  = try parseInt(try need(args, 0, "channel"), "channel")
        let src = try resolveMatrixSource(try need(args, 1, "source"), dev.profile)
        try dev.setMixerSource(channel: ch, source: src)
        print("✓ mixer ch\(ch) ← \(src)")

    case "set-mixgain":
        let ch  = try parseInt(try need(args, 0, "channel"), "channel")
        let bus = try resolveMatrixBus(try need(args, 1, "bus"), dev.profile)
        let db  = try parseDouble(try need(args, 2, "db"), "db")
        try dev.setMixerGain(channel: ch, bus: bus, db: db)
        print("✓ mixer ch\(ch) → \(bus) at \(db) dB")

    case "monitor-hw":
        func readAndPrint() throws {
            let raw = try dev.controlIn(cmd: 0x03, value: 0x0004, index: 0x3c00, length: 4)
            let hex = raw.map { String(format: "%02x", $0) }.joined(separator: " ")
            let s = try dev.getHardwareMonitorControls()
            print("raw: [\(hex)]   knob: \(String(format: "%5.1f", s.potAttenuationDb)) dB   dim: \(s.dim ? "ON " : "off")   mute: \(s.mute ? "ON " : "off")")
        }
        if args.contains("--watch") {
            print("Polling hardware monitor section every 200ms — Ctrl-C to stop.")
            print("Press the front-panel DIM and MUTE buttons and turn the knob.\n")
            while true {
                try readAndPrint()
                usleep(200_000)
            }
        } else {
            try readAndPrint()
        }

    case "probe-output":
        // Verify that a physical output's post-routing gain stage responds:
        // read attenuation, write -40 dB, read back, restore. A stage that
        // exists reads back ≈ -40; a bogus stage errors or reads garbage.
        let arg = try need(args, 0, "wValue|all").lowercased()
        let targets: [PhysicalOutput]
        if arg == "all" {
            targets = dev.profile.physicalOutputs
        } else {
            guard let wv = UInt16(arg),
                  let out = dev.profile.physicalOutputs.first(where: { $0.wValue == wv }) else {
                throw CLIError.usage("wValue must be one of: " +
                    dev.profile.physicalOutputs.map { "\($0.wValue)=\($0.displayName)" }.joined(separator: " "))
            }
            targets = [out]
        }
        print("Probing output gain stages on \(dev.profile.displayName) (stage = wValue+1):\n")
        for out in targets {
            let name = out.displayName.padding(toLength: 12, withPad: " ", startingAt: 0)
            do {
                let attBefore = try dev.getOutputAttenuation(outputWValue: out.wValue)
                let muteBefore = try dev.getOutputMute(outputWValue: out.wValue)
                try dev.setOutputAttenuation(outputWValue: out.wValue, db: -40)
                usleep(30_000)
                let attProbe = try dev.getOutputAttenuation(outputWValue: out.wValue)
                try dev.setOutputMute(outputWValue: out.wValue, muted: !muteBefore)
                usleep(30_000)
                let muteProbe = try dev.getOutputMute(outputWValue: out.wValue)
                // Restore
                try dev.setOutputAttenuation(outputWValue: out.wValue, db: attBefore)
                try dev.setOutputMute(outputWValue: out.wValue, muted: muteBefore)
                let attOK  = abs(attProbe - (-40)) < 1.0
                let muteOK = muteProbe != muteBefore
                let functional = dev.profile.hasGainStage(wValue: out.wValue)
                let verdict = (attOK && muteOK)
                    ? (functional ? "✓ PASS" : "✓ stores (NOT in audio path)")
                    : "✗ FAIL"
                print("  \(name) wValue=\(String(format: "%2d", out.wValue))  " +
                      "att: \(String(format: "%6.1f", attBefore)) → \(String(format: "%6.1f", attProbe)) dB " +
                      "(\(attOK ? "ok" : "NO"))  mute toggle: \(muteOK ? "ok" : "NO")   \(verdict)")
            } catch {
                print("  \(name) wValue=\(String(format: "%2d", out.wValue))  ERROR: \(error)")
            }
        }
        print("""

        PASS = addressable, functional gain stage.
        'stores' = the stage accepts and reads back values but is not in the
        audio path (digital outputs are fixed-level — confirmed on 18i20
        hardware and matching MixControl's FFMonitor<N> sizes).
        """)

    case "save":
        try dev.saveSettingsToHardware()
        print("✓ settings persisted to device flash")

    default:
        print("unknown command '\(cmd)'\n")
        print(usage)
        exit(2)
    }
}

do {
    try main()
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}

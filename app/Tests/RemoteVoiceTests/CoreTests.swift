import Foundation
import Testing
@testable import RemoteVoice

@Suite struct ConfigTests {
    @Test func actionsRoundTripThroughJSON() throws {
        let all: [Action] = [.none, .key("cmd+c"), .media("mute"), .openApp("com.apple.finder"), .shell("true"),
                             .text("hi"), .macro([.key("a"), .delay(10)]), .delay(5), .pushToTalk, .touchMode("next"),
                             .click("right"), .openURL("https://claude.ai"), .runMacro("x"), .openRemoteVoice, .emojiWheel]
        for action in all {
            let data = try JSONEncoder().encode(action)
            #expect(try JSONDecoder().decode(Action.self, from: data) == action)
        }
    }

    @Test func unknownButtonIsRejected() {
        let json = #"{"buttons":{"nope":{"tap":{"type":"none"}}}}"#.data(using: .utf8)!
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(RemoteConfig.self, from: json) }
    }

    @Test func legacyMacroDictionaryIsMigrated() throws {
        let json = #"{"buttons":{},"macros":{"b":[{"type":"key","keys":"a"}],"a":[]}}"#.data(using: .utf8)!
        let config = try JSONDecoder().decode(RemoteConfig.self, from: json)
        #expect(config.macros.map(\.name) == ["a", "b"])
    }

    @Test func defaultConfigIsValid() {
        let config = RemoteConfig.default
        #expect(Set(config.buttons.keys) == Set(RemoteButton.allCases.map(\.rawValue)))
        func check(_ a: Action?) {
            switch a {
            case .key(let k)?: #expect(KeyCombo(k) != nil, "bad combo \(k)")
            case .media(let m)?: #expect(MediaKey(rawValue: m) != nil)
            case .macro(let steps)?: steps.forEach { check($0) }
            case .runMacro(let n)?: #expect(config.macroSteps(n) != nil)
            default: break
            }
        }
        for b in config.buttons.values.map({ $0 }) + config.apps.values.flatMap({ $0.buttons.values }) {
            check(b.tap); check(b.doubleTap); check(b.hold)
        }
    }

    @Test func everyPresetIsValid() {
        for p in Presets.keys + Presets.system + Presets.mouse {
            switch p.action {
            case .key(let k): #expect(KeyCombo(k) != nil, "preset \(p.title): \(k)")
            case .media(let m): #expect(MediaKey(rawValue: m) != nil, "preset \(p.title)")
            case .macro(let s): for case .key(let k) in s { #expect(KeyCombo(k) != nil) }
            default: break
            }
        }
    }

    @Test func appOverrideWinsOverDefault() {
        let config = RemoteConfig.default
        #expect(config.binding(for: .back, bundleID: "com.apple.Safari")?.tap == .key("cmd+w"))
        #expect(config.binding(for: .back, bundleID: "com.example.none")?.tap == .key("escape"))
    }
}

@Suite struct KeyComboTests {
    @Test func parsesModifiers() throws {
        let c = try #require(KeyCombo("cmd+shift+4"))
        #expect(c.flags.contains(.maskCommand) && c.flags.contains(.maskShift))
        #expect(KeyCombo("cmd+nonsense") == nil)
        #expect(KeyCombo("a+b") == nil)
        #expect(KeyCombo("cmd") == nil)
    }
}

@Suite struct ConfigStoreTests {
    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func firstLoadWritesDefault() throws {
        let store = ConfigStore(directory: try tempDir())
        store.load()
        #expect(FileManager.default.fileExists(atPath: store.url.path))
        #expect(store.config == .default)
        #expect(store.lastError == nil)
    }

    @Test func brokenFileKeepsPreviousConfig() throws {
        let store = ConfigStore(directory: try tempDir())
        try Data("{".utf8).write(to: store.url)
        store.load()
        #expect(store.lastError != nil)
        #expect(store.config == .default)
    }

    @Test func v1ConfigIsMigrated() throws {
        let store = ConfigStore(directory: try tempDir())
        try Data(#"{"version":1,"buttons":{"up":{"tap":{"type":"key","keys":"up"}}}}"#.utf8).write(to: store.url)
        store.load()
        #expect(store.config.version == RemoteConfig.currentVersion)
        #expect(store.config.apps["com.microsoft.VSCode"] != nil)
        #expect(store.config.buttons.count == 1)
        #expect(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("config.backup-v1.json").path))
    }
}

@Suite struct SettingsBundleTests {
    @Test func roundTripAndBareConfig() throws {
        var bundle = SettingsBundle(preferences: .init(language: "en"), config: .default)
        bundle.exportedAt = Date(timeIntervalSince1970: 0)
        #expect(try SettingsBundle.decode(bundle.encoded()).config == .default)
        let bare = try JSONEncoder().encode(RemoteConfig.default)
        #expect(try SettingsBundle.decode(bare).config == .default)
    }

    @Test func newerFormatIsRejected() throws {
        var bundle = SettingsBundle(preferences: .init(), config: .default)
        bundle.formatVersion = 99
        #expect(throws: TransferError.self) { try SettingsBundle.decode(bundle.encoded()) }
    }
}

@Suite struct RemoteButtonTests {
    @Test func usagesMapToAllButtons() {
        let pairs: [(UInt32, UInt32)] = [(0x0C, 0x42), (0x0C, 0x43), (0x0C, 0x44), (0x0C, 0x45), (0x0C, 0x80), (0x01, 0x86),
                                         (0x0C, 0x60), (0x0C, 0xCD), (0x0C, 0xE9), (0x0C, 0xEA), (0x0C, 0xE2), (0x0C, 0x04), (0x0C, 0x30)]
        #expect(Set(pairs.compactMap { RemoteButton(page: $0.0, usage: $0.1) }).count == RemoteButton.allCases.count)
        #expect(RemoteButton(page: 0x0C, usage: 0x99) == nil)
    }
}

@Suite struct VoiceParserTests {
    /// One ATT notification carrying a fake Opus frame (TOC 0xB8) wrapped like the Siri Remote does.
    func voiceACL(seq: UInt16) -> Data {
        var value: [UInt8] = [0, 0, UInt8(seq & 0xFF), UInt8(seq >> 8), 20, 0xB8]
        value += [UInt8](repeating: 0x11, count: 19)
        value += [UInt8](repeating: 0, count: 100 - value.count)
        let pdu: [UInt8] = [0x1B, 0x23, 0x00] + value
        let l2cap: [UInt8] = [UInt8(pdu.count & 0xFF), UInt8(pdu.count >> 8), 0x04, 0x00] + pdu
        let acl: [UInt8] = [0x40, 0x20, UInt8(l2cap.count & 0xFF), UInt8(l2cap.count >> 8)] + l2cap
        return Data([0x03] + acl)
    }

    @Test func locksAfterThreeSequentialPackets() {
        var parser = AppleRemoteXPCVoiceParser()
        #expect(parser.ingestXPCPacket(voiceACL(seq: 1)).isEmpty)
        #expect(parser.ingestXPCPacket(voiceACL(seq: 2)).isEmpty)
        #expect(parser.ingestXPCPacket(voiceACL(seq: 3)).count == 3)
        let next = parser.ingestXPCPacket(voiceACL(seq: 4))
        #expect(next.count == 1 && next[0].first == 0xB8 && next[0].count == 20)
        #expect(parser.ingestXPCPacket(Data([1, 2, 3])).isEmpty)
    }
}

@Suite struct LocalizationTests {
    /// Every literal `L("…")` key in the sources has an English translation.
    @Test func everyKeyHasEnglish() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/RemoteVoice").standardized
        var missing: [String] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: sources.path) where file.hasSuffix(".swift") {
            let text = Array(try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
                .split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n"))
            var i = 0
            while i < text.count - 3 {
                guard text[i] == "L", text[i + 1] == "(", text[i + 2] == "\"", i == 0 || !text[i - 1].isLetter else { i += 1; continue }
                var key = "", j = i + 3
                while j < text.count, text[j] != "\"" {
                    if text[j] == "\\", j + 1 < text.count, text[j + 1] == "(" {      // interpolation → %@
                        var depth = 0, inString = false
                        j += 1
                        repeat {
                            if text[j] == "\"" { inString.toggle() }
                            if !inString { if text[j] == "(" { depth += 1 } else if text[j] == ")" { depth -= 1 } }
                            j += 1
                        } while depth > 0 && j < text.count
                        key += "%@"
                        continue
                    }
                    if text[j] == "\\", j + 1 < text.count { key.append(text[j + 1]); j += 2; continue }
                    key.append(text[j]); j += 1
                }
                if key.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }), English.table[key] == nil {
                    missing.append("\(file): \(key)")
                }
                i = j
            }
        }
        #expect(missing.isEmpty, "missing English: \(missing.joined(separator: "\n"))")
    }
}

@Suite struct EmojiWheelTests {
    @Test func directionMapsToSector() {
        // 8 sectors, 0 = up, clockwise; pad y grows upward
        #expect(EmojiWheel.sector(dx: 0, dy: 0.3, count: 8) == 0)
        #expect(EmojiWheel.sector(dx: 0.2, dy: 0.2, count: 8) == 1)
        #expect(EmojiWheel.sector(dx: 0.3, dy: 0, count: 8) == 2)
        #expect(EmojiWheel.sector(dx: 0, dy: -0.3, count: 8) == 4)
        #expect(EmojiWheel.sector(dx: -0.3, dy: 0, count: 8) == 6)
        #expect(EmojiWheel.sector(dx: -0.2, dy: 0.2, count: 8) == 7)
        #expect(EmojiWheel.sector(dx: -0.02, dy: 0.3, count: 8) == 0)   // just left of up still wraps to 0
        #expect(EmojiWheel.sector(dx: 0.3, dy: 0, count: 4) == 1)
    }

    @Test func deadZoneCancels() {
        #expect(EmojiWheel.sector(dx: 0.05, dy: 0.05, count: 8) == nil)
        #expect(EmojiWheel.sector(dx: 0.3, dy: 0, count: 0) == nil)
    }

    @Test func wheelConfigRoundTripsAndDefaults() throws {
        var config = RemoteConfig.default
        config.emojiWheel = ["🐶", "", "✅"]
        config.buttons["tv"] = ButtonBinding(tap: .key("a"), hold: .emojiWheel)
        let data = try JSONEncoder().encode(config)
        let back = try JSONDecoder().decode(RemoteConfig.self, from: data)
        #expect(back.emojiWheel == ["🐶", "", "✅"])
        #expect(back.buttons["tv"]?.hold == .emojiWheel)

        let bare = try JSONDecoder().decode(RemoteConfig.self, from: #"{"buttons":{}}"#.data(using: .utf8)!)
        #expect(bare.emojiWheel == RemoteConfig.defaultEmojiWheel)
    }
}

@Suite struct EmojiWheelGestureTests {
    @Test @MainActor func holdOpensAndReleaseCloses() async throws {
        let engine = GestureEngine()
        var config = RemoteConfig.default
        config.timing.holdMs = 50
        config.buttons["tv"] = ButtonBinding(tap: .key("a"), hold: .emojiWheel)
        engine.config = config
        var events: [Bool] = [], performed: [Action] = []
        engine.emojiWheel = { events.append($0) }
        engine.perform = { performed.append($0) }

        engine.handle(.tv, down: true)
        try await Task.sleep(for: .milliseconds(150))
        engine.handle(.tv, down: false)
        #expect(events == [true, false])
        #expect(performed.isEmpty)

        // a short press is still the tap action
        engine.handle(.tv, down: true)
        engine.handle(.tv, down: false)
        #expect(performed == [.key("a")])
        #expect(events == [true, false])
    }
}

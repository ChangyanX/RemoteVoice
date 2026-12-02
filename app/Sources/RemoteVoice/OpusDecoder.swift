import Foundation

/// libopus loaded at runtime (Homebrew `opus`), 16 kHz mono — the Siri Remote's voice format.
final class OpusDecoder {
    private typealias Create = @convention(c) (Int32, Int32, UnsafeMutablePointer<Int32>) -> OpaquePointer?
    private typealias Decode = @convention(c) (OpaquePointer?, UnsafePointer<UInt8>?, Int32,
                                               UnsafeMutablePointer<Int16>, Int32, Int32) -> Int32
    private typealias Destroy = @convention(c) (OpaquePointer?) -> Void

    private static let searchPaths = [
        Bundle.main.privateFrameworksPath.map { $0 + "/libopus.0.dylib" },
        "/opt/homebrew/opt/opus/lib/libopus.0.dylib",
        "/usr/local/opt/opus/lib/libopus.0.dylib",
    ].compactMap { $0 }

    private let decodeFn: Decode
    private let destroyFn: Destroy
    private let decoder: OpaquePointer
    private var output = [Int16](repeating: 0, count: 5760)

    init?() {
        guard let lib = Self.searchPaths.lazy.compactMap({ dlopen($0, RTLD_NOW) }).first,
              let c = dlsym(lib, "opus_decoder_create"),
              let d = dlsym(lib, "opus_decode"),
              let x = dlsym(lib, "opus_decoder_destroy") else { return nil }
        var error: Int32 = 0
        guard let dec = unsafeBitCast(c, to: Create.self)(16_000, 1, &error), error == 0 else { return nil }
        decoder = dec
        decodeFn = unsafeBitCast(d, to: Decode.self)
        destroyFn = unsafeBitCast(x, to: Destroy.self)
    }

    deinit { destroyFn(decoder) }

    func decode(_ packet: Data) -> [Int16]? {
        let n = packet.withUnsafeBytes { raw in
            decodeFn(decoder, raw.bindMemory(to: UInt8.self).baseAddress, Int32(packet.count), &output, 5760, 0)
        }
        return n > 0 ? Array(output[0..<Int(n)]) : nil
    }
}

import Foundation
import JavaScriptCore

/// Isolated, offline JavaScriptCore context: imported tabs never execute JavaScript.
/// Only the application-bundled alphaTab parser and adapter are evaluated.
final class GuitarProImporter {
  private var cachedContext: JSContext?
  private var cachedLibraryCount = 0
  private var cachedAdapterCount = 0
  private var lastException: String?

  func parseCached(data: Data, filename: String, library: String, adapter: String) -> Result<String, Error> {
    if cachedContext == nil
        || cachedLibraryCount != library.utf8.count
        || cachedAdapterCount != adapter.utf8.count {
      switch Self.makeContext(library: library, adapter: adapter, errorSink: { [weak self] msg in
        self?.lastException = msg
      }) {
      case .success(let ctx):
        cachedContext = ctx
        cachedLibraryCount = library.utf8.count
        cachedAdapterCount = adapter.utf8.count
      case .failure(let err):
        cachedContext = nil
        return .failure(err)
      }
    }
    guard let context = cachedContext else {
      return .failure(Self.failure("Не удалось запустить импорт табулатуры."))
    }
    lastException = nil
    let result = Self.invokeParse(in: context, data: data, filename: filename, errorProvider: { lastException })
    if case .failure = result {
      // Reset context after an exception so subsequent imports start from a clean state.
      cachedContext = nil
    }
    return result
  }

  static func parse(data: Data, filename: String, library: String, adapter: String) -> Result<String, Error> {
    var jsError: String?
    switch makeContext(library: library, adapter: adapter, errorSink: { jsError = $0 }) {
    case .failure(let error):
      return .failure(error)
    case .success(let context):
      return invokeParse(in: context, data: data, filename: filename, errorProvider: { jsError })
    }
  }

  private static func makeContext(
    library: String,
    adapter: String,
    errorSink: @escaping (String?) -> Void
  ) -> Result<JSContext, Error> {
    guard let context = JSContext() else {
      return .failure(failure("Не удалось запустить импорт табулатуры."))
    }
    var initError: String?
    context.exceptionHandler = { _, exception in
      let msg = exception?.toString()
      initError = msg
      errorSink(msg)
    }
    let decode: @convention(block) ([NSNumber], String) -> String = { values, encoding in
      let bytes = Data(values.map { UInt8(truncating: $0) })
      let normalized = encoding.lowercased().replacingOccurrences(of: "_", with: "-")
      let stripBOM: (String) -> String = { text in
        text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
      }
      switch normalized {
      case "utf-16le", "utf-16":
        if let decoded = String(data: bytes, encoding: .utf16LittleEndian) { return stripBOM(decoded) }
      case "utf-16be":
        if let decoded = String(data: bytes, encoding: .utf16BigEndian) { return stripBOM(decoded) }
      case "utf-32le":
        if let decoded = String(data: bytes, encoding: .utf32LittleEndian) { return stripBOM(decoded) }
      case "utf-32be":
        if let decoded = String(data: bytes, encoding: .utf32BigEndian) { return stripBOM(decoded) }
      case "windows-1251", "cp1251":
        if let decoded = String(data: bytes, encoding: .windowsCP1251) { return decoded }
      case "windows-1252", "iso-8859-1":
        if let decoded = String(data: bytes, encoding: .windowsCP1252) { return decoded }
      default:
        if let decoded = String(data: bytes, encoding: .utf8) { return stripBOM(decoded) }
        // Legacy GP3–GP5 files store strings in 8-bit ANSI codepages without BOM.
        if Self.looksLikeWindows1251(bytes), let decoded = String(data: bytes, encoding: .windowsCP1251) {
          return decoded
        }
        if let decoded = String(data: bytes, encoding: .windowsCP1252) { return decoded }
      }
      return String(decoding: bytes, as: UTF8.self)
    }
    let encode: @convention(block) (String) -> [NSNumber] = { $0.utf8.map { NSNumber(value: $0) } }
    context.setObject(decode, forKeyedSubscript: "nativeDecode" as NSString)
    context.setObject(encode, forKeyedSubscript: "nativeEncode" as NSString)
    context.evaluateScript("""
      var process = { [Symbol.toStringTag]: 'process' };
      var console = { log:function(){}, warn:function(){}, error:function(){}, debug:function(){}, info:function(){} };
      var Element = function(){}; Element.prototype.replaceChildren = function(){};
      var TextDecoder = class {
        constructor(enc) { this.encoding = enc || 'utf-8'; }
        decode(buffer) {
          if (!buffer) return '';
          var view = ArrayBuffer.isView(buffer)
            ? new Uint8Array(buffer.buffer, buffer.byteOffset, buffer.byteLength)
            : buffer instanceof ArrayBuffer ? new Uint8Array(buffer) : new Uint8Array(buffer);
          return nativeDecode(Array.from(view), this.encoding);
        }
      };
      var TextEncoder = class { encode(text) { return new Uint8Array(nativeEncode(text)); } };
      function decodeBase64Bytes(b64) {
        var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
        var lookup = new Uint8Array(128);
        for (var i = 0; i < chars.length; i++) lookup[chars.charCodeAt(i)] = i;
        var clean = /[^A-Za-z0-9+/=]/.test(b64) ? b64.replace(/[^A-Za-z0-9+/=]/g, '') : b64;
        if (!clean.length) return new Uint8Array(0);
        var pad = clean.endsWith('==') ? 2 : clean.endsWith('=') ? 1 : 0;
        var outLen = Math.max(0, Math.floor((clean.length * 3) / 4) - pad);
        var out = new Uint8Array(outLen);
        var j = 0;
        for (var k = 0; k + 3 < clean.length; k += 4) {
          var n = (lookup[clean.charCodeAt(k)] << 18) | (lookup[clean.charCodeAt(k + 1)] << 12) |
                  (lookup[clean.charCodeAt(k + 2)] << 6) | lookup[clean.charCodeAt(k + 3)];
          if (j < outLen) out[j++] = (n >> 16) & 255;
          if (j < outLen) out[j++] = (n >> 8) & 255;
          if (j < outLen) out[j++] = n & 255;
        }
        return out;
      }
      """)
    context.evaluateScript(library)
    if let message = initError { return .failure(failure(message)) }
    context.evaluateScript(adapter)
    if let message = initError { return .failure(failure(message)) }
    return .success(context)
  }

  private static func invokeParse(
    in context: JSContext,
    data: Data,
    filename: String,
    errorProvider: () -> String?
  ) -> Result<String, Error> {
    let decodeFn = context.objectForKeyedSubscript("decodeBase64Bytes")
    let byteArray = decodeFn?.call(withArguments: [data.base64EncodedString()]) as Any
    let parsed = context.objectForKeyedSubscript("importGuitarPro")?.call(withArguments: [byteArray, filename])
    if let message = errorProvider() { return .failure(failure(message)) }
    guard let json = parsed?.toString(), json != "undefined" else {
      return .failure(failure("Не удалось прочитать Guitar Pro файл."))
    }
    return .success(json)
  }

  private static func looksLikeWindows1251(_ bytes: Data) -> Bool {
    if bytes.contains(0x98) { return false }
    var asciiLetters = 0
    var cyrillicLetters = 0
    var currentRun = 0
    var maxRun = 0
    for byte in bytes {
      if (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) {
        asciiLetters += 1
        currentRun = 0
      } else if byte >= 0xC0 || byte == 0xA8 || byte == 0xB8 {
        cyrillicLetters += 1
        currentRun += 1
        if currentRun > maxRun { maxRun = currentRun }
      } else {
        currentRun = 0
      }
    }
    return maxRun >= 3 || cyrillicLetters > asciiLetters || (cyrillicLetters > 0 && asciiLetters == 0)
  }

  private static func failure(_ message: String) -> NSError {
    NSError(domain: "GuitarMelody.Import", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

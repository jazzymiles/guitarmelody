import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  static var pendingOpenURLs = [URL]()

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

  override func application(_ application: NSApplication, open urls: [URL]) {
    let fileURLs = urls.filter { $0.isFileURL }
    guard !fileURLs.isEmpty else { return }
    if let bridge = GuitarImportBridge.shared {
      bridge.handleDroppedURLs(fileURLs)
    } else {
      Self.pendingOpenURLs.append(contentsOf: fileURLs)
    }
  }

  override func applicationWillTerminate(_ notification: Notification) {
    GuitarImportBridge.shared?.notifyWillTerminate()
    super.applicationWillTerminate(notification)
  }
}

final class GuitarImportBridge {
  static weak var shared: GuitarImportBridge?
  private var importChannel: FlutterMethodChannel?
  private let importQueue = DispatchQueue(label: "guitarmelody.import", qos: .userInitiated)
  private let importerSession = GuitarProImporter()
  private var isDartReady = false
  private var pendingDroppedFile: (filename: String, data: Data)?

  init(messenger: FlutterBinaryMessenger) {
    Self.shared = self
    importChannel = FlutterMethodChannel(name: "guitarmelody/import", binaryMessenger: messenger)
    importChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "readyForFiles" {
        self?.isDartReady = true
        if let pending = self?.pendingDroppedFile {
          self?.pendingDroppedFile = nil
          self?.deliverFile(filename: pending.filename, data: pending.data)
        }
        result(nil)
        return
      }
      guard call.method == "parseGuitarPro", let args = call.arguments as? [String: Any],
            let bytes = args["bytes"] as? FlutterStandardTypedData,
            let library = args["library"] as? String,
            let adapter = args["adapter"] as? String,
            let filename = args["filename"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard bytes.data.count <= 8_000_000 else {
        result(FlutterError(code: "too_large", message: "Файл больше 8 МБ.", details: nil))
        return
      }
      self?.importQueue.async { [weak self] in
        guard let self else { return }
        let response = self.importerSession.parseCached(
          data: bytes.data,
          filename: filename,
          library: library,
          adapter: adapter
        )
        DispatchQueue.main.async {
          switch response {
          case .success(let json):
            result(json)
          case .failure(let error):
            result(FlutterError(code: "import_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
    if !AppDelegate.pendingOpenURLs.isEmpty {
      let queued = AppDelegate.pendingOpenURLs
      AppDelegate.pendingOpenURLs.removeAll()
      handleDroppedURLs(queued)
    }
  }

  func setDragHover(_ active: Bool) {
    DispatchQueue.main.async { [weak self] in
      self?.importChannel?.invokeMethod("dragHover", arguments: active)
    }
  }

  func notifyWillTerminate() {
    importChannel?.invokeMethod("appWillTerminate", arguments: nil)
  }

  func handleDroppedURLs(_ urls: [URL]) {
    guard let url = urls.first(where: { $0.isFileURL }) else { return }
    importQueue.async { [weak self] in
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
      if values?.isDirectory == true {
        DispatchQueue.main.async {
          self?.importChannel?.invokeMethod("dropError", arguments: "Папки не поддерживаются. Перетащите файл табулатуры.")
        }
        return
      }
      if let size = values?.fileSize, size > 8_000_000 {
        DispatchQueue.main.async {
          self?.importChannel?.invokeMethod("dropError", arguments: "Файл больше 8 МБ. Выберите табулатуру меньшего размера.")
        }
        return
      }
      do {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        if data.count > 8_000_000 {
          DispatchQueue.main.async {
            self?.importChannel?.invokeMethod("dropError", arguments: "Файл больше 8 МБ. Выберите табулатуру меньшего размера.")
          }
          return
        }
        let filename = url.lastPathComponent
        DispatchQueue.main.async {
          self?.deliverFile(filename: filename, data: data)
        }
      } catch {
        DispatchQueue.main.async {
          self?.importChannel?.invokeMethod("dropError", arguments: "Не удалось прочитать перетащенный файл.")
        }
      }
    }
  }

  private func deliverFile(filename: String, data: Data) {
    guard isDartReady else {
      pendingDroppedFile = (filename: filename, data: data)
      return
    }
    importChannel?.invokeMethod("openDroppedFile", arguments: [
      "filename": filename,
      "bytes": FlutterStandardTypedData(bytes: data)
    ])
  }
}

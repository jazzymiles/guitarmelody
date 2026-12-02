import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var guitarAudio: GuitarAudioBridge?
  private var guitarImporter: GuitarImportBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 1280, height: 840))
    self.contentMinSize = NSSize(width: 900, height: 680)
    self.title = "GuitarMelody"
    self.center()
    RegisterGeneratedPlugins(registry: flutterViewController)
    guitarAudio = GuitarAudioBridge(messenger: flutterViewController.engine.binaryMessenger)
    guitarImporter = GuitarImportBridge(messenger: flutterViewController.engine.binaryMessenger)
    registerForDraggedTypes([.fileURL])
    super.awakeFromNib()
  }

  private func extractDraggedFileURLs(_ info: NSDraggingInfo) -> [URL] {
    let urls = info.draggingPasteboard.readObjects(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    ) as? [URL]
    return urls ?? []
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !extractDraggedFileURLs(sender).isEmpty else { return [] }
    guitarImporter?.setDragHover(true)
    return .copy
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    !extractDraggedFileURLs(sender).isEmpty ? .copy : []
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    guitarImporter?.setDragHover(false)
  }

  func draggingEnded(_ sender: NSDraggingInfo) {
    guitarImporter?.setDragHover(false)
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guitarImporter?.setDragHover(false)
    let urls = extractDraggedFileURLs(sender)
    guard !urls.isEmpty else { return false }
    guitarImporter?.handleDroppedURLs(urls)
    return true
  }
}

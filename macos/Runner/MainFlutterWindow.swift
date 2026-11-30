import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "audionotebook/save_panel",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "save",
        let args = call.arguments as? [String: Any],
        let baseName = args["baseName"] as? String,
        let formats = args["formats"] as? [[String: String]]
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let panel = NSSavePanel()
      panel.canCreateDirectories = true
      panel.allowsOtherFileTypes = true
      panel.nameFieldStringValue = baseName + "." + (formats.first?["ext"] ?? "")
      let popup = NSPopUpButton(frame: .zero, pullsDown: false)
      for f in formats { popup.addItem(withTitle: f["label"] ?? "") }
      let handler = SavePanelFormatHandler(panel: panel, baseName: baseName, formats: formats)
      popup.target = handler
      popup.action = #selector(SavePanelFormatHandler.changed(_:))
      popup.sizeToFit()
      let label = NSTextField(labelWithString: "Format:")
      let stack = NSStackView(views: [label, popup])
      stack.spacing = 8
      stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
      panel.accessoryView = stack
      let response = panel.runModal()
      withExtendedLifetime(handler) {}
      if response == .OK, let url = panel.url {
        let idx = max(0, popup.indexOfSelectedItem)
        result(["path": url.path, "ext": formats[idx]["ext"] ?? ""])
      } else {
        result(nil)
      }
    }

    super.awakeFromNib()
  }
}

class SavePanelFormatHandler: NSObject {
  let panel: NSSavePanel
  let baseName: String
  let formats: [[String: String]]

  init(panel: NSSavePanel, baseName: String, formats: [[String: String]]) {
    self.panel = panel
    self.baseName = baseName
    self.formats = formats
  }

  @objc func changed(_ sender: NSPopUpButton) {
    let ext = formats[sender.indexOfSelectedItem]["ext"] ?? ""
    let current = panel.nameFieldStringValue as NSString
    let stem = current.deletingPathExtension
    panel.nameFieldStringValue = (stem.isEmpty ? baseName : stem) + "." + ext
  }
}

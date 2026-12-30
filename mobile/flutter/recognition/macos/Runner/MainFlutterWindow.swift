import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    FlutterMethodChannel(name: "identixia_runtime", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "modelRoot" else { return result(FlutterMethodNotImplemented) }
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("identixia/models")
        result(bundled?.path)
      }

    super.awakeFromNib()
  }
}

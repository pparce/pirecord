import Cocoa
import FlutterMacOS
import Sparkle

/// Versiones completas con Sparkle: la app va en sandbox y no puede sustituirse a sí
/// misma. Solo actúa cuando lo pide Dart (MacInstaller), al aceptar la versión nueva.
final class Updater {
  private let controller = SPUStandardUpdaterController(
    startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

  init(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.pnote/updater", binaryMessenger: messenger)
      .setMethodCallHandler { [controller] call, result in
        guard call.method == "update" else { return result(FlutterMethodNotImplemented) }
        controller.checkForUpdates(nil)
        result(nil)
      }
  }
}

class MainFlutterWindow: NSWindow {
  private var updater: Updater?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    updater = Updater(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

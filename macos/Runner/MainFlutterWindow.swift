import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var screenSecurityChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Keep course content out of screenshots and screen recordings from the
    // first frame. ScreenSecurityService can toggle it via "setSecure".
    self.sharingType = .none
    let channel = FlutterMethodChannel(
      name: "easyedubd/screen_security",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setSecure" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let enabled = (call.arguments as? Bool) ?? true
      self?.sharingType = enabled ? .none : .readOnly
      result(true)
    }
    screenSecurityChannel = channel

    super.awakeFromNib()
  }
}

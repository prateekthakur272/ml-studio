import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var windowChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.setContentSize(NSSize(width: 1240, height: 780))
    self.minSize = NSSize(width: 780, height: 500)
    self.center()
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)

    RegisterGeneratedPlugins(registry: flutterViewController)
    configureWindowChannel(engine: flutterViewController.engine)
    observeFrameChanges()

    super.awakeFromNib()
  }

  private func configureWindowChannel(engine: FlutterEngine) {
    let channel = FlutterMethodChannel(
      name: "ml_studio/window",
      binaryMessenger: engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "startDrag":
        if let event = NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "toggleZoom":
        self.zoom(nil)
        result(nil)
      case "getWindowFrame":
        result(self.frameDictionary())
      case "setWindowFrame":
        result(self.applyFrame(args))
      case "setWindowTitle":
        self.title = args?["title"] as? String ?? "ML Studio"
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    windowChannel = channel
  }

  // MARK: Saved window frame

  private func frameDictionary() -> [String: Double] {
    return [
      "x": Double(frame.origin.x),
      "y": Double(frame.origin.y),
      "width": Double(frame.size.width),
      "height": Double(frame.size.height),
    ]
  }

  /// Applies a saved frame unless it would leave the window off every screen,
  /// for example after a monitor was unplugged.
  private func applyFrame(_ args: [String: Any]?) -> Bool {
    guard let args,
      let x = (args["x"] as? NSNumber)?.doubleValue,
      let y = (args["y"] as? NSNumber)?.doubleValue,
      let width = (args["width"] as? NSNumber)?.doubleValue,
      let height = (args["height"] as? NSNumber)?.doubleValue
    else { return false }
    let wanted = NSRect(
      x: x, y: y,
      width: max(width, minSize.width), height: max(height, minSize.height))
    let visible = NSScreen.screens.contains { screen in
      let overlap = screen.visibleFrame.intersection(wanted)
      return overlap.width >= 120 && overlap.height >= 60
    }
    if !visible { return false }
    setFrame(wanted, display: true)
    return true
  }

  private func observeFrameChanges() {
    let center = NotificationCenter.default
    for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
      center.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        guard let self, let channel = self.windowChannel else { return }
        // Full-screen and minimised frames are not worth restoring.
        if self.styleMask.contains(.fullScreen) || self.isMiniaturized { return }
        channel.invokeMethod("frameChanged", arguments: self.frameDictionary())
      }
    }
  }
}

import Cocoa
import FlutterMacOS
import OpenGL.GL

class MainFlutterWindow: NSWindow {
  private var playbackCapabilities: FlutterMethodChannel?
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "dev.cjn.live/playback_capabilities",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "supportsHardwareVideoRendering" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(MainFlutterWindow.supportsHardwareVideoRendering())
    }
    playbackCapabilities = channel

    super.awakeFromNib()
  }

  // Match media_kit_video's pixel-format requirements without force-unwrapping.
  private static func supportsHardwareVideoRendering() -> Bool {
    let attributes: [CGLPixelFormatAttribute] = [
      kCGLPFAOpenGLProfile,
      CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
      kCGLPFAAccelerated, kCGLPFADoubleBuffer,
      kCGLPFAColorSize, CGLPixelFormatAttribute(rawValue: 64),
      kCGLPFAColorFloat, kCGLPFABackingStore, kCGLPFAAllowOfflineRenderers,
      kCGLPFASupportsAutomaticGraphicsSwitching,
      CGLPixelFormatAttribute(rawValue: 0),
    ]
    var count: GLint = 0
    var format: CGLPixelFormatObj?
    guard CGLChoosePixelFormat(attributes, &format, &count) == kCGLNoError,
          let selected = format else { return false }
    defer { CGLReleasePixelFormat(selected) }
    var context: CGLContextObj?
    guard CGLCreateContext(selected, nil, &context) == kCGLNoError,
          let created = context else { return false }
    CGLReleaseContext(created)
    return true
  }
}

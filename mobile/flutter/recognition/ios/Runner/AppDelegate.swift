import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IdentixiaRuntime") else { return }
    FlutterMethodChannel(name: "identixia_runtime", binaryMessenger: registrar.messenger()).setMethodCallHandler { call, result in
      if call.method == "pasteImage" {
        result(UIPasteboard.general.image?.jpegData(compressionQuality: 0.92))
        return
      }
      if call.method == "videoFrames" {
        let path = (call.arguments as? [String: Any])?["path"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let frames = Self.videoFrames(path)
          DispatchQueue.main.async { result(frames) }
        }
        return
      }
      guard call.method == "modelRoot" else { return result(FlutterMethodNotImplemented) }
      // The app bundles its models as identixia/models; an SDK framework may carry them instead.
      if let bundled = Bundle.main.resourceURL?.appendingPathComponent("identixia/models"),
         FileManager.default.fileExists(atPath: bundled.appendingPathComponent("catalog.ixm").path) {
        return result(bundled.path)
      }
      let framework = Bundle(identifier: "com.identixia.FaceSDK")?.bundleURL
        ?? Bundle.main.privateFrameworksURL!.appendingPathComponent("IdentixiaFaceSDK.framework")
      result(framework.appendingPathComponent("identixia/models").path)
    }
  }

  private static func videoFrames(_ path: String, count: Int = 5) -> [FlutterStandardTypedData] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let loaded = DispatchSemaphore(value: 0)
    var duration = CMTime.zero
    asset.loadValuesAsynchronously(forKeys: ["duration"]) {
      duration = asset.duration
      loaded.signal()
    }
    loaded.wait()
    let seconds = max(CMTimeGetSeconds(duration).isFinite ? CMTimeGetSeconds(duration) : 0, 0.2)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 1600, height: 1600)
    return (0..<count).compactMap { i in
      let time = CMTime(seconds: seconds * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
      guard let image = try? generator.copyCGImage(at: time, actualTime: nil),
            let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.9) else { return nil }
      return FlutterStandardTypedData(bytes: data)
    }
  }
}

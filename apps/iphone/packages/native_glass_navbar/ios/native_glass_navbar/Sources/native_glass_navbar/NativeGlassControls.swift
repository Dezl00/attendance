import Flutter
import UIKit

// Native Liquid Glass controls.
//
// On iOS 26 UIKit draws the glass itself: UISwitch takes the Liquid
// Glass thumb automatically, UIButton gets a glass configuration, and
// the surface uses UIGlassEffect. Before iOS 26 the same controls use
// their classic system styles (tinted/filled capsules, system material
// blur). Nothing is scaled with a transform and no private view
// hierarchy is scanned, so the controls cannot distort.

private func uiColor(fromARGB value: Any?) -> UIColor? {
  guard let number = value as? NSNumber else { return nil }
  let argb = number.intValue
  let a = CGFloat((argb >> 24) & 0xFF) / 255.0
  let r = CGFloat((argb >> 16) & 0xFF) / 255.0
  let g = CGFloat((argb >> 8) & 0xFF) / 255.0
  let b = CGFloat(argb & 0xFF) / 255.0
  return UIColor(red: r, green: g, blue: b, alpha: a)
}

private struct GlassBaseConfig: Equatable {
  var isDark = false
  var isRTL = false
  var reduceMotion = false
  var reduceTransparency = false

  init(from dict: [String: Any]?) {
    guard let dict = dict else { return }
    isDark = dict["isDark"] as? Bool ?? false
    isRTL = dict["isRTL"] as? Bool ?? false
    reduceMotion = dict["reduceMotion"] as? Bool ?? false
    reduceTransparency = dict["reduceTransparency"] as? Bool ?? false
  }

  func apply(to view: UIView) {
    view.overrideUserInterfaceStyle = isDark ? .dark : .light
    view.semanticContentAttribute =
      isRTL ? .forceRightToLeft : .forceLeftToRight
  }
}

private class GlassPlatformView: NSObject, FlutterPlatformView {
  let container = UIView()
  let channel: FlutterMethodChannel

  init(viewId: Int64, messenger: FlutterBinaryMessenger, channelName: String) {
    channel = FlutterMethodChannel(
      name: "\(channelName)_\(viewId)",
      binaryMessenger: messenger
    )
    super.init()
    container.backgroundColor = .clear
    container.isOpaque = false
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "update" {
        self.update(from: call.arguments as? [String: Any])
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func update(from dict: [String: Any]?) {}

  func view() -> UIView { container }

  func pin(_ subview: UIView) {
    subview.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(subview)
    NSLayoutConstraint.activate([
      subview.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      subview.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      subview.topAnchor.constraint(equalTo: container.topAnchor),
      subview.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
  }
}

private class GlassFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  private let make: (Int64, FlutterBinaryMessenger, [String: Any]?) -> GlassPlatformView

  init(
    messenger: FlutterBinaryMessenger,
    make: @escaping (Int64, FlutterBinaryMessenger, [String: Any]?) -> GlassPlatformView
  ) {
    self.messenger = messenger
    self.make = make
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView
  {
    make(viewId, messenger, args as? [String: Any])
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

func registerGlassControls(with registrar: FlutterPluginRegistrar) {
  let messenger = registrar.messenger()
  registrar.register(
    GlassFactory(messenger: messenger) { GlassSwitchView(viewId: $0, messenger: $1, args: $2) },
    withId: "NativeGlassSwitch"
  )
  registrar.register(
    GlassFactory(messenger: messenger) { GlassButtonView(viewId: $0, messenger: $1, args: $2) },
    withId: "NativeGlassButton"
  )
  registrar.register(
    GlassFactory(messenger: messenger) { GlassSurfaceView(viewId: $0, messenger: $1, args: $2) },
    withId: "NativeGlassSurface"
  )
}

// MARK: - Switch

private final class GlassSwitchView: GlassPlatformView {
  private let toggle = UISwitch()
  private var base = GlassBaseConfig(from: nil)
  private var lastValue: Bool?
  private var lastEnabled: Bool?
  private var lastLabel: String?
  private var lastTint: UIColor?

  init(viewId: Int64, messenger: FlutterBinaryMessenger, args: [String: Any]?) {
    super.init(viewId: viewId, messenger: messenger, channelName: "NativeGlassSwitch")
    toggle.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(toggle)
    // Centered at its intrinsic size; never scaled.
    NSLayoutConstraint.activate([
      toggle.centerXAnchor.constraint(equalTo: container.centerXAnchor),
      toggle.centerYAnchor.constraint(equalTo: container.centerYAnchor),
    ])
    toggle.addTarget(self, action: #selector(changed), for: .valueChanged)
    update(from: args)
  }

  @objc private func changed() {
    lastValue = toggle.isOn
    channel.invokeMethod("changed", arguments: ["value": toggle.isOn])
  }

  override func update(from dict: [String: Any]?) {
    guard let dict = dict else { return }
    let newBase = GlassBaseConfig(from: dict)
    if newBase != base {
      base = newBase
      base.apply(to: container)
      base.apply(to: toggle)
    }
    if let value = dict["value"] as? Bool, value != lastValue {
      lastValue = value
      toggle.setOn(value, animated: !base.reduceMotion)
    }
    if let enabled = dict["enabled"] as? Bool, enabled != lastEnabled {
      lastEnabled = enabled
      toggle.isEnabled = enabled
      // A disabled switch must not swallow touches meant for the row
      // or menu item around it.
      container.isUserInteractionEnabled = enabled
    }
    if let label = dict["semanticLabel"] as? String, label != lastLabel {
      lastLabel = label
      toggle.accessibilityLabel = label
    }
    if let tint = uiColor(fromARGB: dict["tintColor"]), tint != lastTint {
      lastTint = tint
      toggle.onTintColor = tint
    }
  }
}

// MARK: - Button

private final class GlassButtonView: GlassPlatformView {
  private let button = UIButton(type: .system)
  private var lastSignature: String?

  init(viewId: Int64, messenger: FlutterBinaryMessenger, args: [String: Any]?) {
    super.init(viewId: viewId, messenger: messenger, channelName: "NativeGlassButton")
    pin(button)
    button.addTarget(self, action: #selector(pressed), for: .touchUpInside)
    update(from: args)
  }

  @objc private func pressed() {
    channel.invokeMethod("pressed", arguments: nil)
  }

  override func update(from dict: [String: Any]?) {
    guard let dict = dict else { return }
    // One signature for the whole configuration: rebuilds that change
    // nothing send nothing and reconfigure nothing.
    let signature = dict.keys.sorted().map { "\($0)=\(String(describing: dict[$0]))" }
      .joined(separator: "|")
    if signature == lastSignature { return }
    lastSignature = signature

    let base = GlassBaseConfig(from: dict)
    base.apply(to: container)
    base.apply(to: button)

    let style = dict["style"] as? String ?? "glass"
    let tint = uiColor(fromARGB: dict["tintColor"])
    let foreground = uiColor(fromARGB: dict["foregroundColor"])
    var config: UIButton.Configuration
    if #available(iOS 26.0, *), !base.reduceTransparency {
      switch style {
      case "prominent":
        config = .prominentGlass()
      case "plain":
        config = .plain()
      default:
        config = .glass()
      }
    } else {
      // Classic system styles before iOS 26, and whenever Reduce
      // Transparency asks for solid fills.
      switch style {
      case "prominent":
        config = .filled()
      case "plain":
        config = .plain()
      default:
        config = .tinted()
      }
    }
    config.cornerStyle = .capsule
    if let tint = tint {
      config.baseBackgroundColor = tint
    }
    if let foreground = foreground {
      config.baseForegroundColor = foreground
    }
    let title = dict["title"] as? String ?? ""
    config.title = title.isEmpty ? nil : title
    let symbol = dict["symbol"] as? String ?? ""
    if !symbol.isEmpty {
      let size = (dict["symbolSize"] as? NSNumber)?.doubleValue ?? 20
      let symbolConfig = UIImage.SymbolConfiguration(
        pointSize: CGFloat(size),
        weight: .regular
      )
      config.image = UIImage(systemName: symbol, withConfiguration: symbolConfig)
      config.imagePadding = title.isEmpty ? 0 : 6
    } else {
      config.image = nil
    }
    config.contentInsets = NSDirectionalEdgeInsets(
      top: 0, leading: title.isEmpty ? 0 : 14,
      bottom: 0, trailing: title.isEmpty ? 0 : 14
    )
    button.configuration = config
    button.isEnabled = dict["enabled"] as? Bool ?? true
    button.accessibilityLabel = dict["semanticLabel"] as? String
  }
}

// MARK: - Surface

private final class GlassSurfaceView: GlassPlatformView {
  private let effectView = UIVisualEffectView(effect: nil)
  private var lastSignature: String?

  init(viewId: Int64, messenger: FlutterBinaryMessenger, args: [String: Any]?) {
    super.init(viewId: viewId, messenger: messenger, channelName: "NativeGlassSurface")
    pin(effectView)
    effectView.isUserInteractionEnabled = false
    container.isUserInteractionEnabled = false
    update(from: args)
  }

  override func update(from dict: [String: Any]?) {
    guard let dict = dict else { return }
    let signature = dict.keys.sorted().map { "\($0)=\(String(describing: dict[$0]))" }
      .joined(separator: "|")
    if signature == lastSignature { return }
    lastSignature = signature

    let base = GlassBaseConfig(from: dict)
    base.apply(to: container)
    base.apply(to: effectView)
    let radius = (dict["cornerRadius"] as? NSNumber)?.doubleValue ?? 22
    effectView.layer.cornerRadius = CGFloat(radius)
    effectView.layer.cornerCurve = .continuous
    effectView.clipsToBounds = true

    if base.reduceTransparency {
      effectView.effect = nil
      effectView.backgroundColor = .secondarySystemBackground
    } else if #available(iOS 26.0, *) {
      let glass = UIGlassEffect(style: .regular)
      glass.isInteractive = false
      if let tint = uiColor(fromARGB: dict["tintColor"]) {
        glass.tintColor = tint
      }
      effectView.backgroundColor = .clear
      effectView.effect = glass
    } else {
      effectView.backgroundColor = .clear
      effectView.effect = UIBlurEffect(style: .systemMaterial)
    }
  }
}

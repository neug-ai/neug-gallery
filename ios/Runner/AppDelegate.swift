import AVKit
import CoreLocation
import CryptoKit
import Flutter
import GalleryVision
import ImageIO
import MapKit
import Photos
import PhotosUI
import UniformTypeIdentifiers
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let photos = GalleryPhotos()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    for name in ["aves/ios/photos", "deckers.thibault/aves/face_analysis"] {
      let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
      channel.setMethodCallHandler(photos.handle)
    }
  }
}

private final class GalleryPhotos {
  private let worker = DispatchQueue(label: "gallery.faces", qos: .userInitiated)
  private let analyzer = FaceAnalyzer()
  private let geocoder = CLGeocoder()
  private var picker: LocationPicker?
  private var presenter: UIViewController? {
    var controller = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
    while let next = controller?.presentedViewController { controller = next }
    return controller
  }

  private func failure(_ message: String) -> FlutterError {
    FlutterError(code: "photos", message: message, details: nil)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "list" {
      let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
      if status == .notDetermined {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { self.list($0, result) }
      } else { list(status, result) }
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    guard let uri = args["uri"] as? String, uri.hasPrefix("ph://"),
          let asset = PHAsset.fetchAssets(withLocalIdentifiers: [String(uri.dropFirst(5))], options: nil).firstObject
    else { result(failure("照片已删除或未授权访问")); return }
    switch call.method {
    case "image", "analyze":
      let scan = call.method == "analyze"
      let pixels = scan ? 1280 : (args["pixels"] as? Int ?? 0)
      guard (1...4096).contains(pixels) else { result(failure("无效的图片尺寸")); return }
      let queue = scan ? worker : DispatchQueue.global(qos: .userInitiated)
      queue.async {
        autoreleasepool {
          let options = PHImageRequestOptions()
          options.isSynchronous = true
          options.deliveryMode = .highQualityFormat
          options.resizeMode = .exact
          let target = CGSize(width: pixels, height: pixels)
          PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFit,
            options: options) { image, _ in
            guard let image else {
              DispatchQueue.main.async { result(scan ? self.failure("无法读取本机照片") : nil) }
              return
            }
            do {
              if scan {
                let faces = try self.analyzer.analyze(image).map { face in
                  var values = face
                  if let bytes = face["crop"] as? Data { values["crop"] = FlutterStandardTypedData(bytes: bytes) }
                  return values
                }
                DispatchQueue.main.async { result(faces) }
              } else {
                let data = args["png"] as? Bool == true ? image.pngData() : image.jpegData(compressionQuality: 0.88)
                DispatchQueue.main.async { result(data.map(FlutterStandardTypedData.init(bytes:))) }
              }
            } catch {
              DispatchQueue.main.async { result(self.failure(error.localizedDescription)) }
            }
          }
        }
      }
    case "address":
      guard let location = asset.location else { result(nil); return }
      geocoder.reverseGeocodeLocation(location) { places, _ in
        guard let place = places?.first else { result(nil); return }
        let parts = [place.name, place.locality, place.administrativeArea, place.country].compactMap { $0 }
        result(["addressLine": parts.joined(separator: ", "), "adminArea": place.administrativeArea,
                "locality": place.locality, "countryName": place.country, "countryCode": place.isoCountryCode].compactMapValues { $0 })
      }
    case "pickLocation":
      guard let presenter, picker == nil else { result(failure("无法打开地图")); return }
      let map = LocationPicker()
      picker = map
      map.center = asset.location?.coordinate
      map.onFinish = { [weak self] point in
        self?.picker = nil
        result(point.map { ["latitude": $0.latitude, "longitude": $0.longitude] })
      }
      let navigation = UINavigationController(rootViewController: map)
      navigation.modalPresentationStyle = .fullScreen
      presenter.present(navigation, animated: true)
    case "edit", "delete":
      let uris = args["uris"] as? [String] ?? [uri]
      guard !uris.isEmpty, uris.allSatisfy({ $0.hasPrefix("ph://") }) else { result(failure("照片列表无效")); return }
      let assets = PHAsset.fetchAssets(withLocalIdentifiers: uris.map { String($0.dropFirst(5)) }, options: nil)
      let deleting = call.method == "delete"
      guard assets.count == uris.count, (0..<assets.count).allSatisfy({ assets[$0].canPerform(deleting ? .delete : .properties) })
      else { result(failure("有照片不可修改，请刷新后重试")); return }
      let date = (args["date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
      var location: CLLocation?
      if let lat = args["latitude"] as? Double, let lon = args["longitude"] as? Double,
         CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
        location = CLLocation(latitude: lat, longitude: lon)
      }
      let remove = args["removeLocation"] as? Bool == true
      guard deleting || date != nil || location != nil || remove else { result(failure("无效的日期或位置")); return }
      PHPhotoLibrary.shared().performChanges {
        if deleting { PHAssetChangeRequest.deleteAssets(assets); return }
        assets.enumerateObjects { item, _, _ in
          let change = PHAssetChangeRequest(for: item)
          if let date { change.creationDate = date }
          if remove || location != nil { change.location = remove ? nil : location }
        }
      } completionHandler: { success, error in
        DispatchQueue.main.async { result(success ? true : self.failure(error?.localizedDescription ?? "未保存修改")) }
      }
    case "play":
      guard let presenter else { result(failure("无法播放")); return }
      if asset.mediaType == .video {
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: nil) { item, _ in
          DispatchQueue.main.async {
            guard let item else { result(self.failure("本机没有可播放的视频")); return }
            let player = AVPlayerViewController()
            player.player = AVPlayer(playerItem: item)
            presenter.present(player, animated: true) { player.player?.play() }
            result(nil)
          }
        }
      } else {
        PHImageManager.default().requestLivePhoto(for: asset, targetSize: CGSize(width: 1600, height: 1600),
          contentMode: .aspectFit, options: nil) { live, info in
          if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
          DispatchQueue.main.async {
            guard let live else { result(self.failure("无法播放实况照片")); return }
            let view = PHLivePhotoView()
            view.livePhoto = live
            view.backgroundColor = .black
            let page = UIViewController()
            page.view = view
            presenter.present(page, animated: true) { view.startPlayback(with: .full) }
            result(nil)
          }
        }
      }
    case "share", "copy", "metadata":
      export(asset, action: call.method, result: result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func list(_ status: PHAuthorizationStatus, _ result: @escaping FlutterResult) {
    guard status == .authorized || status == .limited else {
      DispatchQueue.main.async { result(FlutterError(code: "permission", message: "请在设置中授权相册访问。", details: nil)) }
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let options = PHFetchOptions()
      options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
      options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
      let assets = PHAsset.fetchAssets(with: options)
      var entries = [[String: Any]]()
      assets.enumerateObjects { asset, _, _ in
        let video = asset.mediaType == .video
        let resources = PHAssetResource.assetResources(for: asset)
        let resource = resources.first { $0.type == (video ? .video : .photo) } ?? resources.first
        // Stable across sorting, insertions and permission changes; exact in JSON.
        let id = SHA256.hash(data: Data(asset.localIdentifier.utf8)).prefix(6).reduce(Int64(0)) { ($0 << 8) | Int64($1) }
        var entry: [String: Any] = [
          "uri": "ph://" + asset.localIdentifier, "id": id, "origin": 1,
          "width": asset.pixelWidth, "height": asset.pixelHeight,
          "live": asset.mediaSubtypes.contains(.photoLive),
          "sourceMimeType": resource.flatMap { UTType($0.uniformTypeIdentifier)?.preferredMIMEType } ?? (video ? "video/*" : "image/*")
        ]
        entry["title"] = resource?.originalFilename
        entry["dateModifiedMillis"] = asset.modificationDate.map { Int64($0.timeIntervalSince1970 * 1000) }
        entry["sourceDateTakenMillis"] = asset.creationDate.map { Int64($0.timeIntervalSince1970 * 1000) }
        entry["latitude"] = asset.location?.coordinate.latitude
        entry["longitude"] = asset.location?.coordinate.longitude
        if video { entry["durationMillis"] = Int64(asset.duration * 1000) }
        entries.append(entry)
      }
      let visibleEntries = entries
      DispatchQueue.main.async { result(visibleEntries) }
    }
  }

  private func share(_ value: Any, result: @escaping FlutterResult) {
    guard let presenter else { result(failure("无法打开分享")); return }
    let sheet = UIActivityViewController(activityItems: [value], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = presenter.view
    sheet.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
    presenter.present(sheet, animated: true)
    result(nil)
  }

  private func export(_ asset: PHAsset, action: String, result: @escaping FlutterResult) {
    if asset.mediaType == .video {
      PHImageManager.default().requestAVAsset(forVideo: asset, options: nil) { av, _, _ in
        DispatchQueue.main.async {
          guard let file = av as? AVURLAsset else { result(self.failure("无法读取本机视频")); return }
          self.share(file.url, result: result)
        }
      }
      return
    }
    PHImageManager.default().requestImageDataAndOrientation(for: asset, options: nil) { data, _, _, _ in
      guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else {
        DispatchQueue.main.async { result(self.failure("无法读取本机照片")) }
        return
      }
      if action == "metadata" {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
        let text = properties.keys.sorted().map { "\($0)  \(properties[$0]!)" }.joined(separator: "\n")
        DispatchQueue.main.async { result(text) }
      } else if action == "copy" {
        guard let image = UIImage(data: data) else { DispatchQueue.main.async { result(self.failure("解码失败")) }; return }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let pixels = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
          image.draw(at: .zero)
        }
        guard let clean = pixels.jpegData(compressionQuality: 0.95) else {
          DispatchQueue.main.async { result(self.failure("生成副本失败")) }; return
        }
        PHPhotoLibrary.shared().performChanges {
          PHAssetCreationRequest.forAsset().addResource(with: .photo, data: clean, options: nil)
        } completionHandler: { success, error in
          DispatchQueue.main.async { result(success ? true : self.failure(error?.localizedDescription ?? "保存失败")) }
        }
      } else {
        DispatchQueue.main.async { self.share(data, result: result) }
      }
    }
  }
}

// MapKit handles display coordinates. Only the selected geographic location
// is committed through PhotoKit, after a second confirmation in the gallery.
private final class LocationPicker: UIViewController, UISearchBarDelegate, CLLocationManagerDelegate {
  var center: CLLocationCoordinate2D?
  var onFinish: ((CLLocationCoordinate2D?) -> Void)?
  private let map = MKMapView()
  private let locator = CLLocationManager()
  private var search: MKLocalSearch?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let bar = UISearchBar()
    bar.placeholder = "搜索城市或具体地点"
    bar.delegate = self
    let pin = UIImageView(image: UIImage(systemName: "plus.circle.fill"))
    pin.tintColor = .systemRed
    let here = UIButton(type: .system)
    here.setTitle("使用当前位置", for: .normal)
    here.addTarget(self, action: #selector(locate), for: .touchUpInside)
    let stack = UIStackView(arrangedSubviews: [bar, map, here])
    stack.axis = .vertical
    view.addSubview(stack)
    view.addSubview(pin)
    stack.translatesAutoresizingMaskIntoConstraints = false
    pin.translatesAutoresizingMaskIntoConstraints = false
    let safe = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: safe.topAnchor), stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor), stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      pin.centerXAnchor.constraint(equalTo: map.centerXAnchor), pin.centerYAnchor.constraint(equalTo: map.centerYAnchor),
      here.heightAnchor.constraint(equalToConstant: 48)
    ])
    navigationItem.title = "拖动地图选择中心位置"
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
    navigationItem.rightBarButtonItem?.isEnabled = center != nil
    if let center { show(center) }
    map.delegate = self
    locator.delegate = self
  }

  private func show(_ point: CLLocationCoordinate2D) {
    map.setRegion(MKCoordinateRegion(center: point, latitudinalMeters: 800, longitudinalMeters: 800), animated: false)
    navigationItem.rightBarButtonItem?.isEnabled = true
  }

  private func alert(_ message: String) {
    let popup = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    popup.addAction(UIAlertAction(title: "确定", style: .cancel))
    present(popup, animated: true)
  }

  @objc func cancel() { finish(nil) }
  @objc func done() { finish(map.centerCoordinate) }
  private func finish(_ point: CLLocationCoordinate2D?) {
    search?.cancel()
    let callback = onFinish
    onFinish = nil
    dismiss(animated: true) { callback?(point) }
  }
  @objc func locate() {
    if locator.authorizationStatus == .notDetermined { awaitingAuthorization = true; locator.requestWhenInUseAuthorization() }
    else if locator.authorizationStatus == .denied || locator.authorizationStatus == .restricted { alert("请在系统设置中授权使用位置") }
    else { locator.requestLocation() }
  }
  private var awaitingAuthorization = false
  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard awaitingAuthorization && manager.authorizationStatus != .notDetermined else { return }
    awaitingAuthorization = false
    locate()
  }
  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    if let point = locations.last?.coordinate { show(point) }
  }
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { alert("无法获取当前位置") }
  func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
    searchBar.resignFirstResponder()
    search?.cancel()
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = searchBar.text
    let query = MKLocalSearch(request: request)
    search = query
    query.start { [weak self, weak query] response, _ in
      guard let self, query === self.search else { return }
      guard let matches = response?.mapItems, !matches.isEmpty else { self.alert("没有找到地点"); return }
      let choices = UIAlertController(title: "选择地点", message: nil, preferredStyle: .alert)
      for place in matches.prefix(6) {
        choices.addAction(UIAlertAction(title: place.placemark.title ?? place.name, style: .default) { _ in
          self.show(place.placemark.coordinate)
        })
      }
      choices.addAction(UIAlertAction(title: "取消", style: .cancel))
      self.present(choices, animated: true)
    }
  }
}

extension LocationPicker: MKMapViewDelegate {
  func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
    navigationItem.rightBarButtonItem?.isEnabled = true
  }
}

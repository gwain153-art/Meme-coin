import UIKit
import WebKit
import CoreBluetooth

// Room Lights: a web UI (index.html) with a native Bluetooth LE bridge.
// JS -> native: window.webkit.messageHandlers.ble.postMessage({cmd: ..., ...})
// native -> JS: window.bleEvent({type: ..., ...})

final class BLEBridge: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    weak var webView: WKWebView?
    private var central: CBCentralManager!
    private var found: [UUID: CBPeripheral] = [:]
    private var connected: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var allWritable: [CBCharacteristic] = []
    private let lastKey = "lastDeviceUUID"

    // Characteristics we know, in order of preference, with the protocol they speak.
    private let preferred: [(String, String)] = [
        ("FFF3", "elk"),      // ELK-BLEDOM / Lotus Lamp X / Lotus Lantern
        ("FFD9", "triones"),  // Triones / Happy Lighting
        ("FFE9", "triones"),
        ("FFE1", "elk"),
        ("FFE3", "elk"),
    ]
    private(set) var proto = "elk"

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: messages from JS
    func handle(_ body: [String: Any]) {
        let cmd = body["cmd"] as? String ?? ""
        switch cmd {
        case "scan":
            guard central.state == .poweredOn else { emitState(); return }
            found.removeAll()
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            emit(["type": "scanning", "on": true])
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in self?.stopScan() }
        case "stopScan":
            stopScan()
        case "connect":
            if let s = body["id"] as? String, let id = UUID(uuidString: s) { connect(id) }
        case "disconnect":
            if let p = connected { central.cancelPeripheralConnection(p) }
            UserDefaults.standard.removeObject(forKey: lastKey)
        case "write":
            if let arr = body["bytes"] as? [Any] { write(arr.compactMap { ($0 as? NSNumber)?.uint8Value }) }
        case "useChar":
            if let u = body["uuid"] as? String, let c = allWritable.first(where: { $0.uuid.uuidString == u }) {
                writeChar = c
                proto = (body["proto"] as? String) ?? proto
                emitConnected()
            }
        case "hello":
            emitState()
            if connected != nil { emitConnected() }
        case "haptic":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        default: break
        }
    }

    private func stopScan() {
        if central.isScanning { central.stopScan() }
        emit(["type": "scanning", "on": false])
    }

    private func connect(_ id: UUID) {
        stopScan()
        let p = found[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let peripheral = p else { emit(["type": "error", "message": "Device not found. Scan again."]); return }
        if let old = connected, old.identifier != id { central.cancelPeripheralConnection(old) }
        peripheral.delegate = self
        found[id] = peripheral
        emit(["type": "connecting", "name": peripheral.name ?? "Unnamed"])
        central.connect(peripheral, options: nil)
    }

    private func write(_ bytes: [UInt8]) {
        guard let p = connected, let c = writeChar, !bytes.isEmpty else {
            emit(["type": "error", "message": "Not connected"]); return
        }
        let type: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(Data(bytes), for: c, type: type)
    }

    // MARK: CBCentralManagerDelegate
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        emitState()
        if central.state == .poweredOn, connected == nil,
           let s = UserDefaults.standard.string(forKey: lastKey), let id = UUID(uuidString: s) {
            connect(id)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        found[peripheral.identifier] = peripheral
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        emit(["type": "device", "id": peripheral.identifier.uuidString, "name": name, "rssi": RSSI.intValue])
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = peripheral
        writeChar = nil
        allWritable = []
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        emit(["type": "error", "message": "Couldn't connect: \(error?.localizedDescription ?? "unknown"). Close the Lotus Lamp app and try again."])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if connected?.identifier == peripheral.identifier { connected = nil; writeChar = nil }
        emit(["type": "disconnected"])
    }

    // MARK: CBPeripheralDelegate
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        if services.isEmpty { emit(["type": "error", "message": "No services found on this device."]) }
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
            if !allWritable.contains(where: { $0.uuid == c.uuid }) { allWritable.append(c) }
        }
        pickCharacteristic()
    }

    private func pickCharacteristic() {
        var pick: CBCharacteristic?
        var pickProto = "elk"
        for (uuid, pr) in preferred {
            if let c = allWritable.first(where: { let u = $0.uuid.uuidString.uppercased(); return u == uuid || u.hasPrefix("0000" + uuid + "-") }) {
                pick = c; pickProto = pr; break
            }
        }
        if pick == nil { pick = allWritable.first }
        guard let chosen = pick else { return }
        let firstTime = writeChar == nil
        writeChar = chosen
        proto = pickProto
        if firstTime, let p = connected {
            UserDefaults.standard.set(p.identifier.uuidString, forKey: lastKey)
        }
        emitConnected()
    }

    // MARK: events to JS
    private func emitConnected() {
        guard let p = connected, let c = writeChar else { return }
        emit([
            "type": "connected",
            "id": p.identifier.uuidString,
            "name": p.name ?? "Unnamed",
            "char": c.uuid.uuidString,
            "proto": proto,
            "chars": allWritable.map { $0.uuid.uuidString },
        ])
    }

    private func emitState() {
        let s: String
        switch central.state {
        case .poweredOn: s = "on"
        case .poweredOff: s = "off"
        case .unauthorized: s = "unauthorized"
        case .unsupported: s = "unsupported"
        default: s = "unknown"
        }
        emit(["type": "state", "state": s])
    }

    private func emit(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.bleEvent && window.bleEvent(\(json))", completionHandler: nil)
    }
}

final class LightsViewController: UIViewController, WKScriptMessageHandler {
    private var webView: WKWebView!
    private let ble = BLEBridge()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "ble")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 8/255, green: 8/255, blue: 14/255, alpha: 1)
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        view = webView
        ble.webView = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "ble", let body = message.body as? [String: Any] else { return }
        ble.handle(body)
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = LightsViewController()
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))

import CoreBluetooth
import Flutter
import UIKit

public class ReleepAojConnectPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private static let modelAoj20a = 18
    private static let connectTimeoutSeconds: TimeInterval = 10.0
    private static let serviceUUID = CBUUID(string: "0000FFE0-0000-1000-8000-00805F9B34FB")
    private static let notifyCharUUID = CBUUID(string: "0000FFE1-0000-1000-8000-00805F9B34FB")
    private static let writeCharUUID = CBUUID(string: "0000FFE2-0000-1000-8000-00805F9B34FB")

    private var eventSink: FlutterEventSink?
    private var centralManager: CBCentralManager?
    private var scannedDevices: [String: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?

    private var shouldStartScanWhenReady = false
    private var pendingConnectUUID: String?
    private var connectTimeoutWorkItem: DispatchWorkItem?
    private var rxBuffer: [UInt8] = []
    private var historyTemps: [Float] = []

    public static func register(with registrar: FlutterPluginRegistrar) {
        let methodChannel = FlutterMethodChannel(
            name: "releep_aoj_connect",
            binaryMessenger: registrar.messenger()
        )
        let eventChannel = FlutterEventChannel(
            name: "releep_aoj_connect_events",
            binaryMessenger: registrar.messenger()
        )

        let instance = ReleepAojConnectPlugin()
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)
    }

    // MARK: - FlutterStreamHandler

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }

    // MARK: - MethodChannel

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "startScan":
            let central = ensureCentralManager()
            scannedDevices.removeAll()
            pendingConnectUUID = nil

            switch central.state {
            case .poweredOn:
                shouldStartScanWhenReady = false
                startBleScan()
                result(true)
            case .unknown, .resetting:
                shouldStartScanWhenReady = true
                result(true)
            case .poweredOff, .unauthorized, .unsupported:
                shouldStartScanWhenReady = false
                let message = bleUnavailableMessage(for: central.state)
                emitError(code: "BLE_UNAVAILABLE", message: message)
                result(FlutterError(code: "BLE_UNAVAILABLE", message: message, details: nil))
            @unknown default:
                shouldStartScanWhenReady = false
                let message = "Bluetooth is unavailable."
                emitError(code: "BLE_UNAVAILABLE", message: message)
                result(FlutterError(code: "BLE_UNAVAILABLE", message: message, details: nil))
            }

        case "stopScan":
            shouldStartScanWhenReady = false
            centralManager?.stopScan()
            result(true)

        case "connect":
            let central = ensureCentralManager()
            shouldStartScanWhenReady = false
            central.stopScan()

            let args = call.arguments as? [String: Any]
            guard let mac = args?["mac"] as? String, !mac.isEmpty else {
                result(false)
                return
            }

            switch central.state {
            case .poweredOn:
                let started = connectToDevice(identifier: mac)
                if !started {
                    emitError(code: "DEVICE_NOT_FOUND", message: "Peripheral not found for identifier: \(mac)")
                }
                result(started)
            case .unknown, .resetting:
                pendingConnectUUID = mac
                result(true)
            case .poweredOff, .unauthorized, .unsupported:
                pendingConnectUUID = nil
                let message = bleUnavailableMessage(for: central.state)
                emitError(code: "BLE_UNAVAILABLE", message: message)
                result(FlutterError(code: "BLE_UNAVAILABLE", message: message, details: nil))
            @unknown default:
                pendingConnectUUID = nil
                let message = "Bluetooth is unavailable."
                emitError(code: "BLE_UNAVAILABLE", message: message)
                result(FlutterError(code: "BLE_UNAVAILABLE", message: message, details: nil))
            }

        case "disconnect":
            pendingConnectUUID = nil
            cancelConnectTimeout()
            if let peripheral = connectedPeripheral {
                centralManager?.cancelPeripheralConnection(peripheral)
            }
            result(true)

        case "getFileList":
            historyTemps.removeAll()
            writeCommand(buildCommand(cmd: 0xD3, payload: []))
            result(true)

        case "getInfo":
            writeCommand(buildCommand(cmd: 0xD5, payload: []))
            result(true)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - CoreBluetooth Helpers

    @discardableResult
    private func ensureCentralManager() -> CBCentralManager {
        if let existing = centralManager {
            return existing
        }
        let created = CBCentralManager(delegate: self, queue: nil)
        centralManager = created
        return created
    }

    private func bleUnavailableMessage(for state: CBManagerState) -> String {
        switch state {
        case .poweredOff:
            return "Bluetooth is turned off."
        case .unauthorized:
            return "Bluetooth permission is not granted."
        case .unsupported:
            return "Bluetooth Low Energy is not supported on this device."
        default:
            return "Bluetooth is unavailable."
        }
    }

    /// Matches AOJ-20A advertised names regardless of case or separators
    /// (e.g. "AOJ-20A", "AOJ20A", "aoj_20a"), but not other AOJ models,
    /// because every match is reported as model AOJ-20A.
    private static func isAoj20aName(_ name: String) -> Bool {
        let normalized = name.uppercased().filter { $0.isLetter || $0.isNumber }
        return normalized.contains("AOJ20A")
    }

    private func startBleScan() {
        if let connected = centralManager?.retrieveConnectedPeripherals(withServices: [Self.serviceUUID]) {
            for peripheral in connected {
                let name = (peripheral.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if Self.isAoj20aName(name) {
                    let uuid = peripheral.identifier.uuidString
                    scannedDevices[uuid] = peripheral
                    emitEvent("SCAN_FOUND|\(name)|\(uuid)|0|\(Self.modelAoj20a)")
                }
            }
        }
        centralManager?.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    @discardableResult
    private func connectToDevice(identifier: String) -> Bool {
        var target = scannedDevices[identifier]
        if target == nil, let uuid = UUID(uuidString: identifier) {
            target = centralManager?.retrievePeripherals(withIdentifiers: [uuid]).first
        }

        guard let peripheral = target else {
            return false
        }

        if let existing = connectedPeripheral, existing.identifier != peripheral.identifier {
            centralManager?.cancelPeripheralConnection(existing)
        }

        cancelConnectTimeout()
        rxBuffer.removeAll()
        historyTemps.removeAll()
        writeCharacteristic = nil
        notifyCharacteristic = nil
        connectedPeripheral = peripheral
        peripheral.delegate = self

        let timeoutItem = DispatchWorkItem { [weak self] in
            guard let self = self, self.connectedPeripheral?.identifier == peripheral.identifier else {
                return
            }
            self.centralManager?.cancelPeripheralConnection(peripheral)
            self.connectedPeripheral = nil
            self.writeCharacteristic = nil
            self.notifyCharacteristic = nil
            self.emitEvent("BLE_DISCONNECTED|connect_timeout")
        }
        connectTimeoutWorkItem = timeoutItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectTimeoutSeconds, execute: timeoutItem)

        centralManager?.connect(peripheral, options: nil)
        return true
    }

    private func cancelConnectTimeout() {
        connectTimeoutWorkItem?.cancel()
        connectTimeoutWorkItem = nil
    }

    private func writeCommand(_ data: Data) {
        guard let peripheral = connectedPeripheral, let char = writeCharacteristic else {
            return
        }
        let writeType: CBCharacteristicWriteType = char.properties.contains(.write)
            ? .withResponse
            : .withoutResponse
        peripheral.writeValue(data, for: char, type: writeType)
    }

    private func emitEvent(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(message)
        }
    }

    private func emitError(code: String, message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(FlutterError(code: code, message: message, details: nil))
        }
    }

    // MARK: - AOJ-20A Protocol Framing

    private func buildCommand(cmd: UInt8, payload: [UInt8]) -> Data {
        var bytes: [UInt8] = [0xAA, 0x01, cmd, UInt8(payload.count & 0xFF)]
        bytes.append(contentsOf: payload)
        bytes.append(computeChecksum(bytes))
        return Data(bytes)
    }

    private func buildSetTimeCommand() -> Data {
        let now = Date()
        let cal = Calendar.current
        let year = UInt8(max(0, cal.component(.year, from: now) - 2000) & 0xFF)
        let month = UInt8(cal.component(.month, from: now) & 0xFF)
        let day = UInt8(cal.component(.day, from: now) & 0xFF)
        let hour = UInt8(cal.component(.hour, from: now) & 0xFF)
        let minute = UInt8(cal.component(.minute, from: now) & 0xFF)
        return buildCommand(cmd: 0xD2, payload: [year, month, day, hour, minute])
    }

    private func computeChecksum(_ bytesExcludingChecksum: [UInt8]) -> UInt8 {
        guard bytesExcludingChecksum.count > 1 else { return 0 }
        var xorVal: UInt8 = bytesExcludingChecksum[1]
        for i in 2..<bytesExcludingChecksum.count {
            xorVal ^= bytesExcludingChecksum[i]
        }
        return xorVal
    }

    private func processRxBuffer() {
        while rxBuffer.count >= 5 {
            guard let startIndex = rxBuffer.firstIndex(of: 0xAA) else {
                rxBuffer.removeAll()
                return
            }
            if startIndex > 0 {
                rxBuffer.removeFirst(startIndex)
            }
            if rxBuffer.count < 5 {
                return
            }
            if rxBuffer[1] != 0x01 {
                rxBuffer.removeFirst(1)
                continue
            }

            let cmd = rxBuffer[2]
            let rawLen = Int(rxBuffer[3])
            var payloadLen = rawLen
            if cmd == 0xC1 {
                payloadLen = 3
            } else if cmd == 0xCE {
                payloadLen = 1
            }

            let totalLen = 5 + payloadLen
            if rxBuffer.count < totalLen {
                return
            }

            let packet = Array(rxBuffer.prefix(totalLen))
            let expectedChecksum = computeChecksum(Array(packet.dropLast()))
            if packet[totalLen - 1] == expectedChecksum {
                let payload = Array(packet[4..<(4 + payloadLen)])
                handlePacket(cmd: cmd, rawLen: rawLen, payload: payload)
                rxBuffer.removeFirst(totalLen)
            } else {
                rxBuffer.removeFirst(1)
            }
        }
    }

    private func handlePacket(cmd: UInt8, rawLen: Int, payload: [UInt8]) {
        switch cmd {
        case 0xC1: // MSG_GET_RT_DATA
            guard payload.count >= 3 else { return }
            let rawTemp = (Int(payload[0]) << 8) + Int(payload[1])
            let temp = Float(rawTemp) / 100.0
            let mode = Int(payload[2])
            let modeMess = modeMessage(for: mode)
            emitEvent("RT_TEMP|\(temp)|\(mode)|\(modeMess)")

        case 0xC2: // MSG_SET_TIME
            emitEvent("AOJ_READY|\(Self.modelAoj20a)")

        case 0xC3: // MSG_GET_HISTORY_DATA
            if rawLen != 0 && payload.count > 7 {
                let rawTemp = (Int(payload[6]) << 8) + Int(payload[7])
                let temp = Float(rawTemp) / 100.0
                historyTemps.append(temp)
            } else if let latest = historyTemps.last {
                emitEvent("RT_TEMP|\(latest)|0|")
            }

        case 0xC5: // MSG_GET_DEVICE_DATA
            guard payload.count >= 3 else { return }
            let mode = Int(payload[0])
            let modeMess = modeMessage(for: mode)
            let battery = (Int(payload[1]) & 0xF0) >> 4
            emitEvent("DEV_INFO|\(battery)|\(mode)|\(modeMess)")

        case 0xCE: // MSG_ERROR_CODE
            guard !payload.isEmpty else { return }
            emitError(code: "ERR_TEMP", message: "Error measuring temp")

        default:
            break
        }
    }

    private func modeMessage(for mode: Int) -> String {
        switch mode {
        case 1: return "Adult frontal temperature"
        case 2: return "Children's frontal temperature"
        case 3: return "Ear temperature"
        case 4: return "Material temperature"
        default: return ""
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension ReleepAojConnectPlugin: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if shouldStartScanWhenReady {
                shouldStartScanWhenReady = false
                startBleScan()
            }
            if let pendingUUID = pendingConnectUUID {
                pendingConnectUUID = nil
                if !connectToDevice(identifier: pendingUUID) {
                    emitError(code: "DEVICE_NOT_FOUND", message: "Peripheral not found for identifier: \(pendingUUID)")
                }
            }
        case .poweredOff, .unauthorized, .unsupported:
            if shouldStartScanWhenReady || pendingConnectUUID != nil {
                shouldStartScanWhenReady = false
                pendingConnectUUID = nil
                emitError(code: "BLE_UNAVAILABLE", message: bleUnavailableMessage(for: central.state))
            }
        default:
            break
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let peripheralName = peripheral.name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = !localName.isEmpty ? localName : peripheralName
        guard Self.isAoj20aName(name) else { return }

        let uuid = peripheral.identifier.uuidString
        scannedDevices[uuid] = peripheral
        emitEvent("SCAN_FOUND|\(name)|\(uuid)|\(RSSI.intValue)|\(Self.modelAoj20a)")
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        cancelConnectTimeout()
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        cancelConnectTimeout()
        if connectedPeripheral?.identifier == peripheral.identifier {
            connectedPeripheral = nil
        }
        emitEvent("BLE_DISCONNECTED|\(error?.localizedDescription ?? "connect_failed")")
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        cancelConnectTimeout()
        if connectedPeripheral?.identifier == peripheral.identifier {
            connectedPeripheral = nil
            writeCharacteristic = nil
            notifyCharacteristic = nil
        }
        emitEvent("BLE_DISCONNECTED|\(error?.localizedDescription ?? "disconnected")")
    }
}

// MARK: - CBPeripheralDelegate

extension ReleepAojConnectPlugin: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for service in services where service.uuid == Self.serviceUUID {
            peripheral.discoverCharacteristics(
                [Self.notifyCharUUID, Self.writeCharUUID],
                for: service
            )
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil, let characteristics = service.characteristics else { return }
        for char in characteristics {
            if char.uuid == Self.writeCharUUID {
                writeCharacteristic = char
            } else if char.uuid == Self.notifyCharUUID {
                notifyCharacteristic = char
                peripheral.setNotifyValue(true, for: char)
            }
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, characteristic.uuid == Self.notifyCharUUID, characteristic.isNotifying else {
            return
        }
        emitEvent("BLE_READY|\(peripheral.identifier.uuidString)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, self.connectedPeripheral?.identifier == peripheral.identifier else {
                return
            }
            self.writeCommand(self.buildSetTimeCommand())
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, characteristic.uuid == Self.notifyCharUUID, let data = characteristic.value else {
            return
        }
        rxBuffer.append(contentsOf: data)
        processRxBuffer()
    }
}

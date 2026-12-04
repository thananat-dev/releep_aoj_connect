import 'dart:async';
import 'package:flutter/foundation.dart';
// Flutter 3.47+ deprecates material.dart in favor of package:material_ui,
// which older Flutter versions supported by this package do not have.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:releep_aoj_connect/releep_aoj_connect.dart';

class Aoj20aTestScreen extends StatefulWidget {
  const Aoj20aTestScreen({super.key});

  @override
  State<Aoj20aTestScreen> createState() => _Aoj20aTestScreenState();
}

class _ScannedDevice {
  final String name;
  final String mac;
  final int rssi;
  final int model;
  _ScannedDevice(
      {required this.name,
      required this.mac,
      required this.rssi,
      required this.model});
}

class _Aoj20aTestScreenState extends State<Aoj20aTestScreen> {
  final TextEditingController _macController = TextEditingController(text: "");
  String _status = "ยังไม่ได้เชื่อมต่อ";
  String _temperature = "--";
  String _battery = "--";
  String _mode = "--";
  bool _isConnected = false;
  bool _isScanning = false;
  StreamSubscription<String>? _subscription;
  List<_ScannedDevice> _scanResults = [];

  @override
  void initState() {
    super.initState();
    _initListener();
  }

  void _initListener() {
    _subscription = ReleepAojConnect.eventStream.listen((event) {
      if (event.startsWith("SCAN_FOUND|")) {
        // Format: SCAN_FOUND|name|mac|rssi|model
        final parts = event.split("|");
        if (parts.length >= 5) {
          final device = _ScannedDevice(
            name: parts[1].isNotEmpty ? parts[1] : "Unknown",
            mac: parts[2],
            rssi: int.tryParse(parts[3]) ?? 0,
            model: int.tryParse(parts[4]) ?? 0,
          );
          if (mounted) {
            setState(() {
              // Avoid duplicates by MAC
              final existingIndex =
                  _scanResults.indexWhere((d) => d.mac == device.mac);
              if (existingIndex >= 0) {
                _scanResults[existingIndex] = device;
              } else {
                _scanResults.add(device);
              }
              _status = "พบ ${_scanResults.length} อุปกรณ์ (กำลังสแกน...)";
            });
          }
        }
      } else if (event.startsWith("BLE_READY|")) {
        setState(() {
          _isConnected = true;
          _status = "เชื่อมต่อติดแล้ว! (กำลังเตรียมการ...)";
        });
      } else if (event.startsWith("AOJ_READY|")) {
        setState(() {
          _isConnected = true;
          _status = "อุปกรณ์พร้อมใช้งาน! (ดึงข้อมูลล่าสุด...)";
        });
        // เมื่อพร้อม สั่งให้ดึงข้อมูลอุณหภูมิที่เคยวัดไว้ และข้อมูลแบตเตอรี่
        ReleepAojConnect.getFileList();
        ReleepAojConnect.getInfo();
      } else if (event.startsWith("DEV_INFO|")) {
        final parts = event.split("|");
        setState(() {
          _battery = "${(int.tryParse(parts[1]) ?? 0) * 10}%";
          if (parts.length >= 4) {
            _mode = parts[3];
          }
        });
      } else if (event.startsWith("BLE_DISCONNECTED|")) {
        setState(() {
          _isConnected = false;
          _status = "อุปกรณ์ตัดการเชื่อมต่อ";
          _battery = "--";
          _mode = "--";
        });
      } else if (event.startsWith("RT_TEMP|")) {
        final parts = event.split("|");
        setState(() {
          _temperature = parts[1];
          if (parts.length >= 4) {
            _mode = parts[3];
          }
          _status = "วัดอุณหภูมิสำเร็จ";
        });
      } else if (event.startsWith("ERR_TEMP")) {
        setState(() {
          _status = "เกิดข้อผิดพลาดในการวัด";
        });
      }
    });
  }

  Future<bool> _requestPermissions() async {
    final permissions = defaultTargetPlatform == TargetPlatform.iOS
        ? [Permission.bluetooth]
        : [
            Permission.bluetoothScan,
            Permission.bluetoothConnect,
            Permission.location,
          ];

    Map<Permission, PermissionStatus> statuses = await permissions.request();

    // Sometimes older OS versions return restricted for newer permissions.
    // We just check if they are explicitly denied.
    for (var status in statuses.values) {
      if (status.isDenied || status.isPermanentlyDenied) {
        return false;
      }
    }
    return true;
  }

  void _startScan() async {
    if (_isScanning) return;

    bool hasPermissions = await _requestPermissions();
    if (!hasPermissions) {
      setState(() {
        _status = "โปรดอนุญาตสิทธิ์บลูทูธและตำแหน่ง";
      });
      return;
    }

    setState(() {
      _isScanning = true;
      _scanResults = [];
      _status = "กำลังสแกนหาอุปกรณ์...";
    });

    await ReleepAojConnect.startScan();

    // Auto-stop after 15 seconds
    Future.delayed(const Duration(seconds: 15), () {
      if (_isScanning && mounted) {
        _stopScan();
      }
    });
  }

  void _stopScan() async {
    await ReleepAojConnect.stopScan();
    if (mounted) {
      setState(() {
        _isScanning = false;
        _status = "สแกนเสร็จ พบ ${_scanResults.length} อุปกรณ์";
      });
    }
  }

  void _selectDevice(_ScannedDevice device) {
    setState(() {
      _macController.text = device.mac;
      _status = "เลือกอุปกรณ์ ${device.name} (${device.mac})";
    });
    _stopScan();
    _connectDevice(macAddress: device.mac);
  }

  void _connectDevice({String? macAddress}) async {
    bool hasPermissions = await _requestPermissions();
    if (!hasPermissions) return;

    String mac = macAddress ?? _macController.text.trim();
    if (mac.isEmpty) return;

    setState(() {
      _status = "กำลังพยายามเชื่อมต่อ $mac ...";
      _macController.text = mac;
    });

    await ReleepAojConnect.connect(mac);
    // UI จะอัปเดทอัตโนมัติเมื่อได้รับ event BLE_READY หรือ BLE_DISCONNECTED
  }

  void _disconnectDevice() async {
    await ReleepAojConnect.disconnect();
    setState(() {
      _isConnected = false;
      _status = "ยกเลิกการเชื่อมต่อแล้ว";
      _temperature = "--";
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    ReleepAojConnect.disconnect();
    _macController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Releep AOJ-20A'),
        backgroundColor: Colors.blueAccent,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.thermostat, size: 60, color: Colors.blueAccent),
            const SizedBox(height: 10),
            const Center(
              child: Text(
                "อุณหภูมิที่วัดได้",
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                "$_temperature °C",
                style: const TextStyle(
                  fontSize: 48,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_isConnected)
              Center(
                child: Column(
                  children: [
                    Text(
                      "โหมดการวัด: $_mode",
                      style: const TextStyle(
                          fontSize: 16,
                          color: Colors.blueAccent,
                          fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "แบตเตอรี่: $_battery",
                      style:
                          const TextStyle(fontSize: 14, color: Colors.blueGrey),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  children: [
                    Text(
                      "สถานะ: $_status",
                      style: TextStyle(
                        fontSize: 14,
                        color: _isConnected ? Colors.green : Colors.redAccent,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _macController,
                      decoration: const InputDecoration(
                        labelText: 'MAC Address ของอุปกรณ์',
                        border: OutlineInputBorder(),
                        hintText: 'ex: AA:BB:CC:DD:EE:FF',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        ElevatedButton(
                          onPressed:
                              (_isConnected || _isScanning) ? null : _startScan,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.orangeAccent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                          ),
                          child: _isScanning
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      color: Colors.white, strokeWidth: 2))
                              : const Text('สแกนค้นหา',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 13)),
                        ),
                        ElevatedButton(
                          onPressed: (_isConnected || _isScanning)
                              ? null
                              : () => _connectDevice(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blueAccent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                          ),
                          child: const Text('เชื่อมต่อ',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 13)),
                        ),
                        ElevatedButton(
                          onPressed: _isConnected
                              ? _disconnectDevice
                              : (_isScanning ? _stopScan : null),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                          ),
                          child: Text(
                            _isConnected ? 'ยกเลิก' : 'หยุดสแกน',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // ---- Device List ----
            if (_scanResults.isNotEmpty || _isScanning)
              Expanded(
                child: Card(
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                        child: Text(
                          "อุปกรณ์ที่ค้นพบ (${_scanResults.length}) - กดเลือกเพื่อเชื่อมต่อ:",
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                      const Divider(height: 1),
                      if (_scanResults.isEmpty && _isScanning)
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      if (_scanResults.isNotEmpty)
                        Expanded(
                          child: ListView.separated(
                            itemCount: _scanResults.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final d = _scanResults[index];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.bluetooth,
                                    color: Colors.blueAccent, size: 22),
                                title: Text(d.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14)),
                                subtitle: Text(
                                    'MAC: ${d.mac}  |  RSSI: ${d.rssi}',
                                    style: const TextStyle(fontSize: 12)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _selectDevice(d),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

# releep_aoj_connect

A Flutter plugin for connecting to Viatom/Lepu AOJ-20A thermometer devices via Bluetooth Low Energy (BLE).

## Features

- **Scan**: Search for nearby AOJ-20A devices.
- **Connect/Disconnect**: Seamlessly connect to and disconnect from devices using MAC addresses.
- **Real-time Data**: Listen to a stream of real-time temperature data.
- **Device Info**: Retrieve battery status and current measurement mode.
- **Built-in Test Screen**: Includes a ready-to-use test screen for quick integration and debugging.

## Getting Started

### Installation

Add `releep_aoj_connect` to your `pubspec.yaml` dependencies:

```yaml
dependencies:
  releep_aoj_connect:
    path: ../releep_aoj_connect
```

### Android Permissions

This plugin requires several permissions to work on Android. Add the following to your `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.BLUETOOTH" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
```

### iOS Permissions

Add the following keys to your `ios/Runner/Info.plist`:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>This app uses Bluetooth to connect to AOJ-20A thermometer devices.</string>
<key>NSBluetoothPeripheralUsageDescription</key>
<string>This app uses Bluetooth to connect to AOJ-20A thermometer devices.</string>
```

If you use `Aoj20aTestScreen` (or `permission_handler` for `Permission.bluetooth`), enable `PERMISSION_BLUETOOTH=1` in your `ios/Podfile`:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [
        '$(inherited)',
        'PERMISSION_BLUETOOTH=1',
      ]
    end
  end
end
```

> **Note:** On iOS, CoreBluetooth does not expose hardware MAC addresses, so `SCAN_FOUND` and `BLE_READY` emit the peripheral's `identifier.uuidString`, which you can pass directly to `ReleepAojConnect.connect(...)`.

## Usage

### Using the Built-in Test Screen

The easiest way to test your device is to use the provided `Aoj20aTestScreen`.

```dart
import 'package:releep_aoj_connect/releep_aoj_connect.dart';

// ... inside your widget tree
ElevatedButton(
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const Aoj20aTestScreen()),
    );
  },
  child: const Text('Open AOJ-20A Test Screen'),
)
```

### Basic API Usage

#### Scanning for Devices

```dart
ReleepAojConnect.eventStream.listen((event) {
  if (event.startsWith("SCAN_FOUND|")) {
    // Parse device info: SCAN_FOUND|name|mac|rssi|model
  }
});

await ReleepAojConnect.startScan();
```

#### Connecting to a Device

```dart
bool success = await ReleepAojConnect.connect("AA:BB:CC:DD:EE:FF");
```

#### Listening for Temperature Data

```dart
ReleepAojConnect.eventStream.listen((event) {
  if (event.startsWith("RT_TEMP|")) {
    // Parse temperature: RT_TEMP|value|unit|mode
  }
});
```

## Support

For help getting started with Flutter development, view the [online documentation](https://docs.flutter.dev).


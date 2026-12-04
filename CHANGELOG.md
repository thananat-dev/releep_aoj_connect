## 0.0.3

* Add iOS support using `CoreBluetooth` (`ReleepAojConnectPlugin.swift`).
* Update `Aoj20aTestScreen` to request `Permission.bluetooth` on iOS.
* Add GitHub Actions workflows for CI verification and automated `pub.dev` publishing.
* Document iOS `Info.plist` Bluetooth permissions in `README.md`.

## 0.0.2

* Fix crash on Android 14+ (`registerReceiver` requires `RECEIVER_EXPORTED`/`RECEIVER_NOT_EXPORTED`).
* Bundle a patched LiveEventBus source instead of the `io.github.jeremyliao:live-event-bus-x` maven artifact.

## 0.0.1

* Initial release of `releep_aoj_connect`.
* Support scanning for Viatom/Lepu AOJ-20A devices.
* Support connecting to devices via MAC address.
* Real-time temperature measurement stream.
* Battery and mode info retrieval.
* Built-in `Aoj20aTestScreen` for easy testing.

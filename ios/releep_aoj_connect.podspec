Pod::Spec.new do |s|
  s.name             = 'releep_aoj_connect'
  s.version          = '0.0.3'
  s.summary          = 'A Flutter plugin for connecting to Viatom/Lepu AOJ-20A thermometer devices via BLE.'
  s.description      = <<-DESC
A Flutter plugin for connecting to Viatom/Lepu AOJ-20A thermometer devices via Bluetooth Low Energy (BLE).
                       DESC
  s.homepage         = 'https://github.com/thananat-dev/releep_aoj_connect'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'thananat-dev' => 'thananat-dev@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '12.0'
  s.frameworks = 'CoreBluetooth'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end

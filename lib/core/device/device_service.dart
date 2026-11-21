import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import 'device_info_model.dart';

class DeviceService {
  DeviceService();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  static const _installationKey = 'installation_id';

  Future<String> getInstallationId() async {
    final existing = await _storage.read(key: _installationKey);

    if (existing != null && existing.isNotEmpty) {
      return existing;
    }

    final newId = const Uuid().v4();

    await _storage.write(key: _installationKey, value: newId);

    return newId;
  }

  Future<DeviceInfoModel> getDeviceInfo() async {
    final installationId = await getInstallationId();
    final packageInfo = await PackageInfo.fromPlatform().timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw TimeoutException('PackageInfo timeout'),
    );

    String raw = '';
    String model = '';
    String manufacturer = '';
    String platform = Platform.operatingSystem;
    String osVersion = '';

    if (Platform.isAndroid) {
      final info = await _deviceInfo.androidInfo.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('Android device info timeout'),
      );

      model = info.model;
      manufacturer = info.manufacturer;
      osVersion = info.version.release;

      raw = [
        info.id,
        info.board,
        info.device,
        info.hardware,
        info.product,
        info.manufacturer,
        info.model,
      ].join('|');
    }

    if (Platform.isIOS) {
      final info = await _deviceInfo.iosInfo.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('iOS device info timeout'),
      );

      model = info.utsname.machine;
      manufacturer = "Apple";
      osVersion = info.systemVersion;

      raw = [
        info.identifierForVendor,
        info.model,
        info.systemVersion,
      ].join('|');
    }

    if (Platform.isWindows) {
      final info = await _deviceInfo.windowsInfo.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('Windows device info timeout'),
      );

      model = info.computerName;
      manufacturer = "Microsoft";
      osVersion = info.productName;

      raw = [info.deviceId, info.computerName, info.productName].join('|');
    }

    if (Platform.isMacOS) {
      final info = await _deviceInfo.macOsInfo.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('MacOS device info timeout'),
      );

      model = info.modelName;
      manufacturer = "Apple";
      osVersion = info.osRelease;

      // Hardware UUID + model only. osRelease used to be included, which made
      // every macOS update look like a new device needing re-approval. If the
      // UUID is ever unavailable, fall back to the per-install id so Macs of
      // the same model don't all share one fingerprint.
      final guid = info.systemGUID ?? '';
      raw = [guid.isNotEmpty ? guid : installationId, info.modelName].join('|');
    }

    // Computed after the platform branches above have filled in
    // manufacturer/model (it used to be computed before, so it was always '').
    final deviceName =
        manufacturer.isNotEmpty ? '$manufacturer $model' : model;

    final fingerprint = sha256.convert(utf8.encode(raw)).toString();

    return DeviceInfoModel(
      installationId: installationId,
      fingerprint: fingerprint,
      platform: platform,
      model: model,
      manufacturer: manufacturer,
      osVersion: osVersion,
      appVersion: packageInfo.version,
      device_name: deviceName,
    );
  }

  Future<void> clearInstallation() async {
    await _storage.delete(key: _installationKey);
  }
}

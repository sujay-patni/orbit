import 'package:doorbell/doorbell.dart';
import 'package:doorbell_flutter/doorbell_flutter.dart';
import 'package:orbit/core/platform/orbit_platform.dart';

abstract interface class AgentGatewayPlatform {
  Future<String?> applicationId();
  Future<Registration?> loadRegistration();
  Future<void> saveRegistration(Registration registration);
  Future<InstallKey> loadKey({required bool create});
  GrantStore get grants;
  Future<bool> authenticate();
  Future<void> cancelAuthentication();
}

class AndroidAgentGatewayPlatform implements AgentGatewayPlatform {
  const AndroidAgentGatewayPlatform();

  @override
  Future<String?> applicationId() => OrbitPlatform.applicationId();

  @override
  Future<Registration?> loadRegistration() => const AndroidRegistrationStore().load();

  @override
  Future<void> saveRegistration(Registration registration) => const AndroidRegistrationStore().save(registration);

  @override
  Future<InstallKey> loadKey({required bool create}) => AndroidInstallKey.load(create: create);

  @override
  GrantStore get grants => const AndroidGrantStore();

  @override
  Future<bool> authenticate() => authenticateWithAndroidBiometrics();

  @override
  Future<void> cancelAuthentication() => cancelAndroidBiometrics();
}

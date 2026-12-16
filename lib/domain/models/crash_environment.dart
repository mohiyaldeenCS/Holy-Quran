/// What the app knows about itself and the device when an error is caught
/// (NF-21, D-243 (4)). A part the app cannot read is null, never guessed.
final class CrashEnvironment {
  const CrashEnvironment({
    this.appVersion,
    this.appBuild,
    this.osName,
    this.osVersion,
    this.deviceModel,
  });

  final String? appVersion;
  final String? appBuild;
  final String? osName;
  final String? osVersion;
  final String? deviceModel;

  @override
  bool operator ==(Object other) =>
      other is CrashEnvironment &&
      other.appVersion == appVersion &&
      other.appBuild == appBuild &&
      other.osName == osName &&
      other.osVersion == osVersion &&
      other.deviceModel == deviceModel;

  @override
  int get hashCode =>
      Object.hash(appVersion, appBuild, osName, osVersion, deviceModel);
}

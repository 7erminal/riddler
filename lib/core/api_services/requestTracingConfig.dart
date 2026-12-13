import 'package:ridlers/core/api_services/api_paths.dart';

/// Backend host allowlist and build-time tracing switch.
class RequestTracingConfig {
  RequestTracingConfig({
    Iterable<String> allowedBackendHosts = const ['api.ridlers.com'],
    this.enabled = true,
  }) : allowedBackendHosts = Set.unmodifiable(
         allowedBackendHosts
             .map((host) => host.trim().toLowerCase())
             .where((host) => host.isNotEmpty),
       );

  static const bool tracingEnabled = bool.fromEnvironment(
    'TRACING_ENABLED',
    defaultValue: true,
  );
  static const String _extraAllowedHosts = String.fromEnvironment(
    'BACKEND_ALLOWED_HOSTS',
    defaultValue: '',
  );

  final Set<String> allowedBackendHosts;
  final bool enabled;

  factory RequestTracingConfig.fromEnvironment() {
    final configuredHosts = _extraAllowedHosts
        .split(',')
        .map((host) => host.trim())
        .where((host) => host.isNotEmpty);
    return RequestTracingConfig(
      allowedBackendHosts: {
        Uri.parse(ApiPaths.baseUrl).host,
        ...configuredHosts,
      },
      enabled: tracingEnabled,
    );
  }

  /// Uses exact parsed-host equality. Suffix and substring matches are unsafe.
  bool allows(Uri uri) => allowedBackendHosts.contains(uri.host.toLowerCase());
}

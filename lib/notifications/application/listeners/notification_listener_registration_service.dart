typedef NotificationListenerEntryPoint = void Function();

abstract interface class NotificationListenerRegistrationGateway {
  bool get isSupported;

  Future<bool> isAccessGranted();

  Future<void> requestPermissionsIfDenied();

  Future<void> initialize(NotificationListenerEntryPoint callback);

  /// Recreate the native listener service so its Flutter engine is started
  /// with the callback registered by [initialize].
  Future<void> restart();
}

class NotificationListenerRegistrationService {
  NotificationListenerRegistrationService({
    required NotificationListenerRegistrationGateway gateway,
    required NotificationListenerEntryPoint callback,
  }) : _gateway = gateway,
       _callback = callback;

  final NotificationListenerRegistrationGateway _gateway;
  final NotificationListenerEntryPoint _callback;

  bool _callbackInitialized = false;
  bool _registered = false;
  Future<bool>? _registrationInProgress;

  Future<bool> ensureRegistered() {
    if (_registered) return Future<bool>.value(true);
    return _registrationInProgress ??= _register();
  }

  Future<bool> _register() async {
    try {
      if (!_gateway.isSupported) return false;

      // Register the Dart callback before checking (or requesting) access.
      // Android can start the native listener service as soon as notification
      // access is granted, and the plugin only starts Dart when a callback is
      // already stored at engine creation time. See issue #900.
      if (!_callbackInitialized) {
        await _gateway.initialize(_callback);
        _callbackInitialized = true;
      }

      bool granted = await _gateway.isAccessGranted();
      if (!granted) {
        await _gateway.requestPermissionsIfDenied();
        granted = await _gateway.isAccessGranted();
      }
      if (!granted) return false;

      // The service may already be running from an earlier engine creation
      // that had no callback (for example after "Clear app data"). Recreate it
      // so the running engine picks up the callback registered above.
      await _gateway.restart();
      _registered = true;
      return true;
    } finally {
      _registrationInProgress = null;
    }
  }
}

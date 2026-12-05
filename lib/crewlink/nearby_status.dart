// v2.38.2: Nearby Connections status codes, decoded. The table is read from the ConnectionsStatusCodes class inside the
// play-services-nearby 19.2.0 library this app ships (not from memory), so the log says
// "8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION" instead of a bare number.
const nearbyStatusNames = <int, String>{
  13: 'STATUS_ERROR',
  8000: 'STATUS_NETWORK_NOT_CONNECTED',
  8001: 'STATUS_ALREADY_ADVERTISING',
  8002: 'STATUS_ALREADY_DISCOVERING',
  8003: 'STATUS_ALREADY_CONNECTED_TO_ENDPOINT',
  8004: 'STATUS_CONNECTION_REJECTED',
  8005: 'STATUS_NOT_CONNECTED_TO_ENDPOINT',
  8007: 'STATUS_RADIO_ERROR',
  8008: 'STATUS_ALREADY_HAVE_ACTIVE_STRATEGY',
  8009: 'STATUS_OUT_OF_ORDER_API_CALL',
  8011: 'STATUS_ENDPOINT_UNKNOWN',
  8012: 'STATUS_ENDPOINT_IO_ERROR',
  8013: 'STATUS_PAYLOAD_IO_ERROR',
  8025: 'MISSING_SETTING_LOCATION_MUST_BE_ON',
  8029: 'MISSING_PERMISSION_NEARBY_WIFI_DEVICES',
  8030: 'MISSING_PERMISSION_BLUETOOTH',
  8031: 'MISSING_PERMISSION_BLUETOOTH_ADMIN',
  8032: 'MISSING_PERMISSION_ACCESS_WIFI_STATE',
  8033: 'MISSING_PERMISSION_CHANGE_WIFI_STATE',
  8034: 'MISSING_PERMISSION_ACCESS_COARSE_LOCATION',
  8035: 'MISSING_PERMISSION_RECORD_AUDIO',
  8036: 'MISSING_PERMISSION_ACCESS_FINE_LOCATION',
  8037: 'MISSING_PERMISSION_BLUETOOTH_SCAN',
  8038: 'MISSING_PERMISSION_BLUETOOTH_ADVERTISE',
  8039: 'MISSING_PERMISSION_BLUETOOTH_CONNECT',
  8050: 'API_CONNECTION_FAILED_ALREADY_IN_USE',
};

/// The first Nearby status code in an error text ("PlatformException(Failure, 8034: MISSING_…, null, null)"), or null.
int? nearbyStatusCode(Object e) {
  final m = RegExp(r'\b(8[0-9]{3})\b').firstMatch('$e');
  if (m == null) return null;
  final c = int.parse(m.group(1)!);
  return nearbyStatusNames.containsKey(c) ? c : null;
}

/// "8034 MISSING_PERMISSION_ACCESS_COARSE_LOCATION", or null when [e] has no known code.
String? nearbyStatusLabel(Object e) {
  final c = nearbyStatusCode(e);
  return c == null ? null : '$c ${nearbyStatusNames[c]}';
}

/// The permission statuses that mean Location is missing (Nearby discovery needs it, even on Android 13+).
bool nearbyNeedsLocation(Object e) { final c = nearbyStatusCode(e); return c == 8034 || c == 8036 || c == 8025; }
/// Statuses that mean a Nearby devices (Bluetooth / Wi-Fi) permission is missing.
bool nearbyNeedsNearbyDevices(Object e) { final c = nearbyStatusCode(e); return c != null && (c == 8029 || (c >= 8030 && c <= 8033) || (c >= 8037 && c <= 8039)); }
/// 8001 / 8002: it is already running, which is what we wanted.
bool nearbyAlreadyRunning(Object e) { final c = nearbyStatusCode(e); return c == 8001 || c == 8002; }

/// A Nearby start that failed, with the step and the decoded status.
class NearbyStartError implements Exception {
  final String step; // 'advertising' | 'discovery'
  final Object cause;
  const NearbyStartError(this.step, this.cause);
  @override
  String toString() {
    final l = nearbyStatusLabel(cause);
    return l != null ? '$step failed: $l' : '$step failed: $cause';
  }
}

import 'package:connectivity_plus/connectivity_plus.dart';

/// Tells the import provider whether downloading now would use mobile data.
///
/// Abstracted so import tests never touch a platform channel.
abstract class NetworkInfo {
  Future<bool> isMobileData();
}

/// [NetworkInfo] backed by connectivity_plus.
class ConnectivityNetworkInfo implements NetworkInfo {
  final Connectivity _connectivity;

  ConnectivityNetworkInfo({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  @override
  Future<bool> isMobileData() async {
    final results = await _connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.mobile) == false) return false;
    // A phone can report both Wi-Fi and mobile; only warn when no wired/wifi
    // transport is active.
    return !results.contains(ConnectivityResult.wifi) &&
        !results.contains(ConnectivityResult.ethernet) &&
        !results.contains(ConnectivityResult.vpn);
  }
}

// Central app config — pehle hardcoded IPs/timeouts kai files mein bikhre the.
// Ab ek jagah. Local WiFi app hai (LAN), isliye HTTP theek hai.

class AppConfig {
  AppConfig._();

  // ---- backend hosts (LAN) ----
  static const String server = 'http://192.168.20.146:8100'; // jaat-dash
  static const String router = 'http://192.168.20.1'; // OpenWrt hotspot
  static const String watchBase = 'http://192.168.20.146:8093'; // video server
  static const String adminUserId = '@jaat:matrix.lan';
  static const String matrixDomain = 'matrix.lan';

  // ---- timeouts ----
  static const Duration appTimeout = Duration(seconds: 8);
  static const Duration matrixTimeout = Duration(seconds: 12);
  static const Duration syncTimeout = Duration(seconds: 35); // long-poll 30s + slack
  static const Duration registerTimeout = Duration(seconds: 45);
  static const Duration mediaTimeout = Duration(seconds: 30);

  // ---- polling intervals ----
  static const Duration infoPoll = Duration(seconds: 5);
  static const Duration sigPoll = Duration(seconds: 4);
  static const Duration alertsPoll = Duration(seconds: 30);
  static const Duration updatePoll = Duration(minutes: 30);
  static const Duration bannerRefresh = Duration(minutes: 10);
  static const Duration locationInterval = Duration(minutes: 3);

  // ---- data / cache ----
  static const int dataLimitGb = 100;
  static const int voiceCacheMax = 12;

  // ---- storage keys ----
  static const String kSession = 'mx_session_v2';
  static const String kFriends = 'jaat_friends_v1';
  static const String kNicks = 'jaat_nicks_v1';
  static const String kDeletedRooms = 'jaat_deleted_rooms_v1';
}
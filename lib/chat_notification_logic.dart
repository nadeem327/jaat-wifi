/// Pure decision for incoming chat notifications.
///
/// Admin aur friend dono messages isi rule se notification karte hain:
/// sirf naya (non-mine) message, pehla sync seed hone ke baad, app background
/// me ho aur usi chat screen khuli na ho.
bool shouldNotifyIncomingChat({
  required bool mine,
  required bool background,
  required bool seeded,
  required bool chatVisible,
}) {
  return !mine && background && seeded && !chatVisible;
}

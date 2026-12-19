/// Where inside a detection box the zone test is anchored.
enum DuetZoneAnchor {
  /// Geometric center of the box.
  center,

  /// Middle of the bottom edge. Best for people and vehicles, where "in
  /// the zone" means standing on it: a head that crosses a doorway zone
  /// should not count.
  bottomCenter,
}

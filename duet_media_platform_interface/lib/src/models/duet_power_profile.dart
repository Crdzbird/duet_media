/// Preset balance between detection responsiveness and device heat.
///
/// Every setting a profile applies is available individually on
/// `DuetFrameAnalysisConfig`; the profile exists because the good
/// combinations are not obvious, and the wrong one is why a phone gets
/// hot. Build one with `DuetFrameAnalysisConfig.forProfile`.
///
/// Figures below are Pixel 7 Pro measurements (`baselines/pixel-7-pro.md`),
/// single camera, static scene.
enum DuetPowerProfile {
  /// Lowest power. Analysis CPU measured at ~0.24 cores versus ~0.76
  /// ungated - the same cost as running no model at all - by inferring
  /// only on motion, holding analysis to ~20% of the frame budget, and
  /// shedding cadence one thermal rung earlier than the other profiles.
  ///
  /// Detections still arrive promptly when something moves; what you
  /// give up is fast reaction to changes motion detection cannot see
  /// (a subject already in frame that never moves), bounded by the
  /// keep-alive.
  ///
  /// Best suited to scenes that MOVE. On a mostly-still scene,
  /// `modelOnMotionOnly` on its own measured the same power at four
  /// times the analysed cadence - gating removes the inference, after
  /// which eco's extra cadence reduction only costs responsiveness.
  eco,

  /// Middle ground: every frame is a detection candidate, but analysis
  /// is capped at about half the frame budget so a slow model or a
  /// warming device costs cadence rather than heat.
  balanced,

  /// Maximum responsiveness: analyse every frame with no load cap. The
  /// right choice for short interactive sessions, and the wrong one for
  /// anything sustained - this is roughly the configuration that gets
  /// devices hot.
  performance,
}

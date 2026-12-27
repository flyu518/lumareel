/// Applies a number of mouse-wheel notches to the current volume.
///
/// Each positive notch raises the volume by 0.05 and each negative notch
/// lowers it by 0.05. The result stays within 0.0–1.0.
double volumeAfterNotch(double current, int notches) {
  return (current + notches * 0.05).clamp(0.0, 1.0).toDouble();
}

/// Converts Lumareel's normalized 0.0–1.0 volume to media_kit's 0–100 scale.
///
/// media_kit's `Player.setVolume` uses 0.0–100.0 (default 100.0); passing the
/// normalized value directly made maximum volume only 1% and effectively silent.
double playerVolumeFromNormalized(double volume) {
  return volume.clamp(0.0, 1.0).toDouble() * 100.0;
}

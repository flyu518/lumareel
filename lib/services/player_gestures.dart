/// Applies a number of mouse-wheel notches to the current volume.
///
/// Each positive notch raises the volume by 0.05 and each negative notch
/// lowers it by 0.05. The result stays within 0.0–1.0.
double volumeAfterNotch(double current, int notches) {
  return (current + notches * 0.05).clamp(0.0, 1.0).toDouble();
}

/// Pure rules for the plain Space playback shortcut used by the app shell.
///
/// The widget layer still owns focus / route detection; this helper keeps the
/// state-independent parts (no media, inline A-B / segments editing) in one
/// testable place.
class PlaybackShortcutGuard {
  const PlaybackShortcutGuard({
    required this.hasMedia,
    this.loopEditing = false,
    this.segmentEditing = false,
    this.editingText = false,
    this.hasActiveModal = false,
  });

  final bool hasMedia;
  final bool loopEditing;
  final bool segmentEditing;
  final bool editingText;
  final bool hasActiveModal;

  /// True when Space should call [LumareelController.togglePlay].
  bool get allowsSpaceToggle =>
      hasMedia &&
      !loopEditing &&
      !segmentEditing &&
      !editingText &&
      !hasActiveModal;
}

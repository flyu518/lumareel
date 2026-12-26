/// Lightweight description of an audio track exposed to the UI.
class AudioTrackOption {
  const AudioTrackOption({
    required this.id,
    required this.label,
    this.details = '',
  });

  final String id;
  final String label;
  final String details;

  String get displayName => details.isEmpty ? label : '$label · $details';
}

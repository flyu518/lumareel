/// Indices to try after the current item finishes playing.
///
/// Without [wrap] only later items are returned. With [wrap] the order is:
/// later items, earlier items, then the current index itself (which lets a
/// single-item list replay the same video). Items are tried in order and
/// missing files are skipped by the controller.
List<int> playlistAdvanceOrder(
  int length,
  int currentIndex, {
  required bool wrap,
}) {
  if (length <= 0) return const [];
  final current = currentIndex.clamp(0, length - 1).toInt();
  final order = <int>[
    for (var i = current + 1; i < length; i++) i,
  ];
  if (wrap) {
    for (var i = 0; i < current; i++) {
      order.add(i);
    }
    order.add(current);
  }
  return order;
}

/// Indices to try when the user manually picks the previous item.
///
/// Without [wrap] only earlier items are returned. With [wrap] the order is:
/// earlier items, later items in reverse order, then the current index itself.
/// The controller skips the current index for manual navigation, so a
/// single-item list offers no previous target.
List<int> playlistPreviousOrder(
  int length,
  int currentIndex, {
  required bool wrap,
}) {
  if (length <= 0) return const [];
  final current = currentIndex.clamp(0, length - 1).toInt();
  final order = <int>[
    for (var i = current - 1; i >= 0; i--) i,
  ];
  if (wrap) {
    for (var i = length - 1; i > current; i--) {
      order.add(i);
    }
    order.add(current);
  }
  return order;
}

/// Which key owns [position] when [count] keys share [span] edge to edge.
///
/// Keys meet at a shared boundary and do not overlap. A point on the leading
/// edge belongs to the first key; a point on the trailing edge is outside.
int contiguousKeyIndex(double position, double span, int count) {
  if (count <= 0 || span <= 0 || !position.isFinite || !span.isFinite) {
    return -1;
  }
  if (position < 0 || position >= span) return -1;
  final index = (position * count / span).floor();
  if (index >= count) return count - 1;
  return index;
}

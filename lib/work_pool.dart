Future<List<R>> mapLimit<T, R>(
  List<T> items,
  int limit,
  Future<R> Function(T) run,
) async {
  if (limit < 1) throw ArgumentError.value(limit, 'limit');
  final result = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      result[i] = await run(items[i]);
    }
  }

  await Future.wait([
    for (var i = 0; i < limit && i < items.length; i++) worker(),
  ]);
  return result.cast<R>();
}

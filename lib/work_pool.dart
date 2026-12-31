const libraryScanBatchSize = 5;

Future<void> forEachScanBatch<T>(
  List<T> items,
  Future<void> Function(List<T> batch) handle,
) async {
  for (var i = 0; i < items.length; i += libraryScanBatchSize) {
    final end = i + libraryScanBatchSize;
    await handle(items.sublist(i, end > items.length ? items.length : end));
  }
}

Future<List<T>> mapLimit<S, T>(
  Iterable<S> items,
  int limit,
  Future<T> Function(S item) work,
) async {
  final list = items.toList();
  if (list.isEmpty) return <T>[];
  final out = List<T?>.filled(list.length, null);
  var next = 0;
  Future<void> worker() async {
    while (true) {
      final index = next++;
      if (index >= list.length) return;
      out[index] = await work(list[index]);
    }
  }

  final workers = limit < 1 ? 1 : limit;
  await Future.wait([
    for (var i = 0; i < workers && i < list.length; i++) worker(),
  ]);
  return [for (final item in out) item as T];
}

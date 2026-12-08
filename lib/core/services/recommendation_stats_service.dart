import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:breakfast_buddy/core/services/item_pair_stats.dart';
import 'package:breakfast_buddy/core/services/order_training_data.dart';

/// Reads and rebuilds the one document the "goes well with" rows use:
/// stats/item_pairs.
///
/// Clients read that small document instead of pulling the whole orders
/// collection, and the rebuild runs from the admin dashboard, so nothing
/// here depends on a deployed Cloud Function.
class RecommendationStatsService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const String collection = 'stats';
  static const String document = 'item_pairs';
  static const int minCount = 2;
  static const Duration _cacheLifetime = Duration(minutes: 10);

  ItemPairStats? _cached;
  DateTime? _cachedAt;
  Future<ItemPairStats?>? _inFlight;

  DocumentReference<Map<String, dynamic>> get _statsDocument {
    return _firestore.collection(collection).doc(document);
  }

  /// The saved pairs, or null when the document is missing, empty, or
  /// cannot be read (rules, offline). Callers show nothing in that case.
  Future<ItemPairStats?> load({bool forceRefresh = false}) {
    final cached = _cached;
    final cachedAt = _cachedAt;

    if (!forceRefresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheLifetime) {
      return Future<ItemPairStats?>.value(cached);
    }

    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final future = _read();
    _inFlight = future;

    return future;
  }

  Future<ItemPairStats?> _read() async {
    try {
      final snapshot = await _statsDocument.get();
      final data = snapshot.data();

      if (data == null) return null;

      final stats = ItemPairStats.fromMap(data);

      if (stats.isEmpty) return null;

      _cached = stats;
      _cachedAt = DateTime.now();

      return stats;
    } catch (_) {
      return _cached;
    } finally {
      _inFlight = null;
    }
  }

  /// Rebuilds the document from the current training data. Throws when the
  /// write is refused, so the admin screen can say what happened.
  Future<ItemPairStats> rebuild() async {
    final training = await OrderTrainingDataLoader.instance.load(
      forceRefresh: true,
    );

    final stats = ItemPairStats.buildFromTransactions(
      training.transactions,
      minCount: minCount,
      generatedAt: DateTime.now(),
    );

    await _statsDocument.set(stats.toMap());

    _cached = stats;
    _cachedAt = DateTime.now();

    return stats;
  }
}

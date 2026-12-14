import 'package:cloud_firestore/cloud_firestore.dart';

/// The orders the recommender learns from.
///
/// One place builds this data so every screen learns from the same orders
/// with the same filters:
/// - cancelled orders are dropped: they never reached the customer, so
///   they say nothing about what people like;
/// - demo orders (userId "demo_customer") are dropped: they are sample
///   data added from the admin profile, not real behaviour;
/// - every item is keyed by productId, so renaming a product no longer
///   splits it into two different items.
class OrderTrainingData {
  static const String demoCustomerId = 'demo_customer';
  static const String cancelledStatus = 'cancelled';
  static const String deliveredStatus = 'delivered';

  /// How many usable orders the data was built from.
  final int orderCount;

  /// Every order as the set of product ids it contains.
  final List<Set<String>> transactions;

  /// When each order was created, in the same order as [transactions].
  final List<DateTime?> orderDates;

  /// How many orders contain each product id.
  final Map<String, int> itemCounts;

  /// Pairs seen in the same order. pairCounts[a][b] counts the orders
  /// that contain both a and b, stored once per pair (a before b).
  final Map<String, Map<String, int>> pairCounts;

  /// productId -> name, taken from the orders themselves so a product
  /// that was deleted from the menu can still be displayed.
  final Map<String, String> productNames;

  /// True when no real orders were available and non-cancelled demo orders
  /// were used as a fallback so demos and fresh shops can preview pairs.
  final bool includesDemoOrders;

  const OrderTrainingData({
    required this.orderCount,
    required this.transactions,
    required this.orderDates,
    required this.itemCounts,
    required this.pairCounts,
    required this.productNames,
    this.includesDemoOrders = false,
  });

  static const OrderTrainingData empty = OrderTrainingData(
    orderCount: 0,
    transactions: <Set<String>>[],
    orderDates: <DateTime?>[],
    itemCounts: <String, int>{},
    pairCounts: <String, Map<String, int>>{},
    productNames: <String, String>{},
    includesDemoOrders: false,
  );

  /// Builds the data from the order documents, skipping cancelled orders.
  ///
  /// Demo orders (`userId == "demo_customer"`) are excluded whenever at least
  /// one real order exists. If the shop has no real orders yet and
  /// [includeDemoFallback] is true, non-cancelled demo orders are used so
  /// "Add demo orders -> Rebuild recommendations" works on a fresh project.
  factory OrderTrainingData.fromOrderDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, {
    bool includeDemoFallback = true,
  }) {
    return OrderTrainingData.fromOrderMaps(
      docs.map((doc) => doc.data()).toList(),
      includeDemoFallback: includeDemoFallback,
    );
  }

  /// Pure-Dart builder from raw order maps (also used by unit tests).
  factory OrderTrainingData.fromOrderMaps(
    List<Map<String, dynamic>> orders, {
    bool includeDemoFallback = true,
  }) {
    final realData = _buildFromOrderMaps(orders, includeDemo: false);

    if (realData.orderCount > 0 || !includeDemoFallback) {
      return realData;
    }

    final fallbackData = _buildFromOrderMaps(orders, includeDemo: true);

    if (fallbackData.orderCount == 0) {
      return realData;
    }

    return OrderTrainingData(
      orderCount: fallbackData.orderCount,
      transactions: fallbackData.transactions,
      orderDates: fallbackData.orderDates,
      itemCounts: fallbackData.itemCounts,
      pairCounts: fallbackData.pairCounts,
      productNames: fallbackData.productNames,
      includesDemoOrders: true,
    );
  }

  static OrderTrainingData _buildFromOrderMaps(
    List<Map<String, dynamic>> orders, {
    required bool includeDemo,
  }) {
    final transactions = <Set<String>>[];
    final orderDates = <DateTime?>[];
    final itemCounts = <String, int>{};
    final pairCounts = <String, Map<String, int>>{};
    final productNames = <String, String>{};

    for (final data in orders) {
      if (!includeDemo && (data['userId'] ?? '').toString() == demoCustomerId) {
        continue;
      }
      if ((data['status'] ?? '').toString() == cancelledStatus) continue;

      final rawItems = (data['items'] as List<dynamic>?) ?? const <dynamic>[];
      final items = <String>{};

      for (final item in rawItems.whereType<Map<String, dynamic>>()) {
        final productId = (item['productId'] ?? '').toString().trim();
        final productName = (item['productName'] ?? '').toString().trim();

        // Older orders may miss the id; the name is the fallback so those
        // orders still count instead of disappearing.
        final key = productId.isNotEmpty ? productId : productName;

        if (key.isEmpty) continue;

        items.add(key);

        if (productName.isNotEmpty && !productNames.containsKey(key)) {
          productNames[key] = productName;
        }
      }

      if (items.isEmpty) continue;

      transactions.add(items);
      orderDates.add(_parseOrderDate(data['createdAt']));

      final sorted = items.toList()..sort();

      for (final id in sorted) {
        itemCounts[id] = (itemCounts[id] ?? 0) + 1;
      }

      for (var i = 0; i < sorted.length; i++) {
        for (var j = i + 1; j < sorted.length; j++) {
          final first = sorted[i];
          final second = sorted[j];
          final row = pairCounts.putIfAbsent(first, () => <String, int>{});

          row[second] = (row[second] ?? 0) + 1;
        }
      }
    }

    return OrderTrainingData(
      orderCount: transactions.length,
      transactions: transactions,
      orderDates: orderDates,
      itemCounts: itemCounts,
      pairCounts: pairCounts,
      productNames: productNames,
    );
  }

  static DateTime? _parseOrderDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  /// Builds the same data from the aggregate document the admin rebuild
  /// saves as `stats/order_signals`.
  ///
  /// That document holds only product ids, order dates and product names,
  /// never a customer, so a customer device can learn from every order
  /// without being allowed to read the orders collection itself.
  factory OrderTrainingData.fromAggregateMap(Map<String, dynamic> map) {
    final transactions = <Set<String>>[];
    final orderDates = <DateTime?>[];
    final itemCounts = <String, int>{};
    final pairCounts = <String, Map<String, int>>{};

    final rawOrders = (map['orders'] as List<dynamic>?) ?? const <dynamic>[];

    for (final rawOrder in rawOrders) {
      if (rawOrder is! Map) continue;

      final items = <String>{};

      for (final rawId
          in (rawOrder['items'] as List<dynamic>?) ?? const <dynamic>[]) {
        final id = rawId.toString().trim();

        if (id.isNotEmpty) items.add(id);
      }

      if (items.isEmpty) continue;

      transactions.add(items);

      final at = rawOrder['at'];

      orderDates.add(at is String ? DateTime.tryParse(at) : null);

      final sorted = items.toList()..sort();

      for (final id in sorted) {
        itemCounts[id] = (itemCounts[id] ?? 0) + 1;
      }

      for (var i = 0; i < sorted.length; i++) {
        for (var j = i + 1; j < sorted.length; j++) {
          final row = pairCounts.putIfAbsent(sorted[i], () => <String, int>{});

          row[sorted[j]] = (row[sorted[j]] ?? 0) + 1;
        }
      }
    }

    final productNames = <String, String>{};

    final rawNames =
        (map['productNames'] as Map<dynamic, dynamic>?) ?? const {};

    rawNames.forEach((key, value) {
      final id = key.toString();
      final name = value.toString();

      if (id.isNotEmpty && name.isNotEmpty) productNames[id] = name;
    });

    return OrderTrainingData(
      orderCount: transactions.length,
      transactions: transactions,
      orderDates: orderDates,
      itemCounts: itemCounts,
      pairCounts: pairCounts,
      productNames: productNames,
    );
  }

  /// The aggregate document form: product ids and dates only, so it can be
  /// handed to every customer device without exposing a single order.
  Map<String, dynamic> toAggregateMap() {
    return <String, dynamic>{
      'orderCount': transactions.length,
      'orders': <Map<String, dynamic>>[
        for (var i = 0; i < transactions.length; i++)
          <String, dynamic>{
            'items': transactions[i].toList()..sort(),
            'at': orderDates[i]?.toUtc().toIso8601String(),
          },
      ],
      'productNames': productNames,
    };
  }

  /// How many orders contain both products.
  int pairCount(String firstId, String secondId) {
    if (firstId == secondId) return itemCounts[firstId] ?? 0;

    final forward = pairCounts[firstId]?[secondId];
    if (forward != null) return forward;

    return pairCounts[secondId]?[firstId] ?? 0;
  }

  /// P(consequent | antecedent): out of the orders that contain
  /// [antecedentId], how many also contain [consequentId].
  double confidence(String antecedentId, String consequentId) {
    final antecedentCount = itemCounts[antecedentId] ?? 0;

    if (antecedentCount == 0) return 0;

    return pairCount(antecedentId, consequentId) / antecedentCount;
  }

  /// How many orders created in the last [days] days contain the product.
  int countInLastDays(String productId, int days, {DateTime? now}) {
    final from = (now ?? DateTime.now()).subtract(Duration(days: days));
    var count = 0;

    for (var i = 0; i < transactions.length; i++) {
      final date = orderDates[i];

      if (date == null || date.isBefore(from)) continue;
      if (transactions[i].contains(productId)) count++;
    }

    return count;
  }

  /// What usually gets ordered together with [currentIds], strongest
  /// first: productId -> confidence.
  Map<String, double> suggestionsFor(Set<String> currentIds, {int limit = 20}) {
    if (currentIds.isEmpty) return const <String, double>{};

    final best = <String, double>{};

    for (final antecedent in currentIds) {
      if ((itemCounts[antecedent] ?? 0) == 0) continue;

      for (final candidate in itemCounts.keys) {
        if (currentIds.contains(candidate)) continue;

        final value = confidence(antecedent, candidate);

        if (value <= 0) continue;
        if (value > (best[candidate] ?? 0)) best[candidate] = value;
      }
    }

    if (best.isEmpty) return const <String, double>{};

    final sorted = best.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return <String, double>{
      for (final entry in sorted.take(limit)) entry.key: entry.value,
    };
  }
}

/// Reads the orders once and keeps them for a few minutes, so the combos
/// screen and the personalized rail do not each read the whole collection.
class OrderTrainingDataLoader {
  OrderTrainingDataLoader._();

  static final OrderTrainingDataLoader instance = OrderTrainingDataLoader._();

  static const Duration _cacheLifetime = Duration(minutes: 5);
  static const int _maxOrders = 500;

  OrderTrainingData? _cached;
  DateTime? _cachedAt;
  Future<OrderTrainingData>? _inFlight;

  Future<OrderTrainingData> load({bool forceRefresh = false}) {
    final cached = _cached;
    final cachedAt = _cachedAt;

    if (!forceRefresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheLifetime) {
      return Future<OrderTrainingData>.value(cached);
    }

    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final future = _read();
    _inFlight = future;

    return future;
  }

  /// The document the admin rebuild writes. Every customer device reads
  /// this instead of the orders collection, which the rules keep private.
  static const String collection = 'stats';
  static const String document = 'order_signals';

  Future<OrderTrainingData> _read() async {
    try {
      // The aggregate document first: it is small, holds no customer data,
      // and is the only thing a customer is allowed to read.
      final snapshot = await FirebaseFirestore.instance
          .collection(collection)
          .doc(document)
          .get();

      final aggregate = snapshot.data();

      if (aggregate != null) {
        final data = OrderTrainingData.fromAggregateMap(aggregate);

        if (data.orderCount > 0) {
          _cached = data;
          _cachedAt = DateTime.now();

          return data;
        }
      }

      // Nothing rebuilt yet (a fresh project, or the admin is signed in):
      // fall back to the orders themselves, which only an admin may read.
      return await loadFromOrders();
    } catch (_) {
      // Offline, or the rules do not allow it: keep what we already have
      // instead of breaking the screen.
      return _cached ?? OrderTrainingData.empty;
    } finally {
      _inFlight = null;
    }
  }

  /// Reads the orders collection directly. Admin only under the rules, and
  /// the path the rebuild uses so it never learns from its own old output.
  Future<OrderTrainingData> loadFromOrders() async {
    try {
      // Newest first. A plain limit() returns the documents in id order,
      // which is not the recent behaviour we want to learn from.
      final snapshot = await FirebaseFirestore.instance
          .collection('orders')
          .orderBy('createdAt', descending: true)
          .limit(_maxOrders)
          .get();

      final data = OrderTrainingData.fromOrderDocs(snapshot.docs);

      _cached = data;
      _cachedAt = DateTime.now();

      return data;
    } catch (_) {
      return _cached ?? OrderTrainingData.empty;
    }
  }
}

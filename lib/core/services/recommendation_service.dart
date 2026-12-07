import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:breakfast_buddy/core/services/apriori.dart';
import 'package:breakfast_buddy/models/product_model.dart';

// Builds the smart recommendations and smart meal combos from the
// orders stored in Firestore, using the Apriori algorithm.
//
// The idea in short:
// 1. Read the recent orders from the "orders" collection.
// 2. Turn every order into a set of product names.
// 3. Run Apriori on those sets to find rules like
//    "customers who order X usually also order Y".
// 4. Use the rules for combos and for "you might also like" suggestions.
class RecommendationService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Support and confidence thresholds. With few demo orders these low
  // values still produce visible rules; they can be raised as the
  // restaurant collects more orders.
  static const double _minSupport = 0.05;
  static const double _minConfidence = 0.2;

  List<Set<String>>? _cachedTransactions;
  DateTime? _cacheTime;

  // Reads the recent orders and turns each one into a set of product
  // names. Cached for a few minutes so opening the combos screen does
  // not re-read all orders every time.
  Future<List<Set<String>>> _loadTransactions() async {
    final cacheValid =
        _cachedTransactions != null &&
        _cacheTime != null &&
        DateTime.now().difference(_cacheTime!).inMinutes < 5;

    if (cacheValid) {
      return _cachedTransactions!;
    }

    final snapshot = await _firestore.collection('orders').limit(500).get();

    final transactions = snapshot.docs.map((doc) {
      final items = (doc.data()['items'] as List<dynamic>?) ?? [];

      return items
          .whereType<Map<String, dynamic>>()
          .map((item) => (item['productName'] ?? '').toString())
          .where((name) => name.isNotEmpty)
          .toSet();
    }).toList();

    _cachedTransactions = transactions;
    _cacheTime = DateTime.now();

    return transactions;
  }

  // All association rules found in the orders, strongest first.
  Future<List<AssociationRule>> getRules() async {
    final transactions = await _loadTransactions();

    const apriori = Apriori(
      minSupport: _minSupport,
      minConfidence: _minConfidence,
    );

    return apriori.run(transactions);
  }

  // Suggestions based on what the customer is looking at right now,
  // for example the products already in the cart.
  Future<List<String>> getSuggestionsFor(
    Set<String> currentProductNames,
  ) async {
    if (currentProductNames.isEmpty) return [];

    final transactions = await _loadTransactions();

    const apriori = Apriori(
      minSupport: _minSupport,
      minConfidence: _minConfidence,
    );

    return apriori.recommendFor(transactions, currentProductNames);
  }

  // The suggested products themselves, resolved from the product names
  // that Apriori recommends for the given items (a cart, a favorite
  // list, or the product the customer is looking at).
  Future<List<ProductModel>> getSuggestedProducts(
    Set<String> currentProductNames, {
    int limit = 10,
  }) async {
    final names = await getSuggestionsFor(currentProductNames);

    if (names.isEmpty) return [];

    final snapshot = await _firestore.collection('products').get();

    final productsByName = <String, ProductModel>{};

    for (final doc in snapshot.docs) {
      final product = ProductModel.fromMap(doc.id, doc.data());

      if (product.isAvailable) {
        productsByName[product.name] = product;
      }
    }

    return names
        .map((name) => productsByName[name])
        .whereType<ProductModel>()
        .take(limit)
        .toList();
  }

  // How many orders were used to build the rules. Shown on the combos
  // screen so it is clear the suggestions come from real orders.
  Future<int> getOrderCountUsed() async {
    final transactions = await _loadTransactions();

    return transactions.length;
  }
}

/// Pure Dart implementation of the Apriori association-rule algorithm.
///
/// It takes a list of transactions (each transaction is the set of product
/// names in one order) and finds rules of the shape:
///
///   {croissant} -> {coffee}
///
/// meaning "customers who ordered a croissant usually also order coffee".
///
/// For every rule it computes:
/// - support: how often the items appear together out of all orders.
/// - confidence: out of the orders that contain the antecedent, how many
///   also contain the consequent.
/// - lift: how much more likely the consequent is with the antecedent
///   compared to random. A lift above 1 means the pair is really linked.
///
/// This file has no Flutter or Firebase imports so it can be unit tested
/// and reused anywhere.
library;

class AssociationRule {
  final Set<String> antecedent;
  final Set<String> consequent;
  final double support;
  final double confidence;
  final double lift;

  const AssociationRule({
    required this.antecedent,
    required this.consequent,
    required this.support,
    required this.confidence,
    required this.lift,
  });

  @override
  String toString() {
    return '${antecedent.join(' + ')} -> ${consequent.join(' + ')} '
        '(support: ${support.toStringAsFixed(2)}, '
        'confidence: ${confidence.toStringAsFixed(2)}, '
        'lift: ${lift.toStringAsFixed(2)})';
  }
}

class Apriori {
  /// Minimum fraction of orders that must contain a rule's items
  /// for the rule to be kept.
  final double minSupport;

  /// Minimum confidence for a rule to be kept.
  final double minConfidence;

  const Apriori({this.minSupport = 0.05, this.minConfidence = 0.3});

  List<AssociationRule> run(List<Set<String>> transactions) {
    final cleanTransactions = transactions
        .where((transaction) => transaction.isNotEmpty)
        .toList();

    if (cleanTransactions.isEmpty) return [];

    final totalCount = cleanTransactions.length;

    // Step 1: count how many orders contain each single item.
    final singleCounts = <String, int>{};
    for (final transaction in cleanTransactions) {
      for (final item in transaction) {
        singleCounts[item] = (singleCounts[item] ?? 0) + 1;
      }
    }

    // Keep only the items that pass the minimum support.
    final frequentSingles = singleCounts.entries
        .where((entry) => entry.value / totalCount >= minSupport)
        .map((entry) => entry.key)
        .toSet();

    if (frequentSingles.length < 2) return [];

    // Step 2: count pairs built only from the frequent items.
    // Apriori idea: a pair can only be frequent if both of its
    // single items are frequent, so we never count hopeless pairs.
    // Note: sets do not compare by value in Dart, so each pair is
    // keyed by its two names sorted and joined.
    final pairCounts = <String, int>{};
    final pairItems = <String, List<String>>{};
    for (final transaction in cleanTransactions) {
      final items = transaction.where(frequentSingles.contains).toList();

      for (var i = 0; i < items.length; i++) {
        for (var j = i + 1; j < items.length; j++) {
          final pair = [items[i], items[j]]..sort();
          final key = pair.join('\u0001');
          pairCounts[key] = (pairCounts[key] ?? 0) + 1;
          pairItems[key] = pair;
        }
      }
    }

    // Step 3: turn frequent pairs into rules in both directions.
    final rules = <AssociationRule>[];

    pairCounts.forEach((key, count) {
      final pair = pairItems[key]!;
      final support = count / totalCount;

      if (support < minSupport) return;

      final items = pair;

      for (var i = 0; i < items.length; i++) {
        final antecedent = {items[i]};
        final consequent = {items[1 - i]};

        final antecedentCount = singleCounts[items[i]] ?? 0;
        final consequentCount = singleCounts[items[1 - i]] ?? 0;

        if (antecedentCount == 0) continue;

        final confidence = count / antecedentCount;

        if (confidence < minConfidence) continue;

        final consequentSupport = consequentCount / totalCount;
        final lift = consequentSupport > 0
            ? confidence / consequentSupport
            : 0.0;

        rules.add(
          AssociationRule(
            antecedent: antecedent,
            consequent: consequent,
            support: support,
            confidence: confidence,
            lift: lift,
          ),
        );
      }
    });

    // Strongest rules first.
    rules.sort((a, b) {
      final confidenceCompare = b.confidence.compareTo(a.confidence);
      if (confidenceCompare != 0) return confidenceCompare;
      return b.support.compareTo(a.support);
    });

    return rules;
  }

  /// Given what the customer already has (cart, favorites or past orders),
  /// returns the suggested product names ordered by confidence.
  List<String> recommendFor(
    List<Set<String>> transactions,
    Set<String> currentItems, {
    int limit = 10,
  }) {
    if (currentItems.isEmpty) return [];

    final rules = run(transactions);
    final suggestions = <String>[];

    for (final rule in rules) {
      final matches = rule.antecedent.every(currentItems.contains);
      final isNew = rule.consequent.every((item) {
        return !currentItems.contains(item);
      });

      if (matches && isNew) {
        for (final item in rule.consequent) {
          if (!suggestions.contains(item)) {
            suggestions.add(item);
          }
        }
      }

      if (suggestions.length >= limit) break;
    }

    return suggestions.take(limit).toList();
  }
}

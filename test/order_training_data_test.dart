import 'package:flutter_test/flutter_test.dart';

import 'package:breakfast_buddy/core/services/order_training_data.dart';

void main() {
  final now = DateTime.utc(2026, 12, 11, 9);

  OrderTrainingData sample() {
    return OrderTrainingData(
      orderCount: 3,
      transactions: <Set<String>>[
        <String>{'prod_croissant', 'prod_feteer'},
        <String>{'prod_croissant', 'prod_feteer'},
        <String>{'prod_pancakes', 'prod_tea'},
      ],
      orderDates: <DateTime?>[
        now.subtract(const Duration(days: 2)),
        now.subtract(const Duration(days: 20)),
        now.subtract(const Duration(days: 40)),
      ],
      itemCounts: <String, int>{
        'prod_croissant': 2,
        'prod_feteer': 2,
        'prod_pancakes': 1,
        'prod_tea': 1,
      },
      pairCounts: <String, Map<String, int>>{
        'prod_croissant': <String, int>{'prod_feteer': 2},
        'prod_pancakes': <String, int>{'prod_tea': 1},
      },
      productNames: <String, String>{
        'prod_croissant': 'Butter Croissant',
        'prod_feteer': 'Feteer Meshaltet',
      },
    );
  }

  group('OrderTrainingData aggregate document', () {
    test('round trips the pairs, the dates and the names', () {
      final original = sample();
      final restored =
          OrderTrainingData.fromAggregateMap(original.toAggregateMap());

      expect(restored.orderCount, original.orderCount);
      expect(restored.itemCounts, original.itemCounts);
      expect(restored.productNames, original.productNames);
      expect(restored.pairCount('prod_croissant', 'prod_feteer'), 2);
      expect(
        restored.confidence('prod_croissant', 'prod_feteer'),
        original.confidence('prod_croissant', 'prod_feteer'),
      );
      expect(restored.countInLastDays('prod_croissant', 30, now: now), 2);
      expect(restored.countInLastDays('prod_pancakes', 30, now: now), 0);
    });

    test('holds no customer detail at all', () {
      final map = sample().toAggregateMap();
      final text = map.toString();

      expect(text.contains('userId'), isFalse);
      expect(text.contains('address'), isFalse);
      expect(text.contains('phone'), isFalse);
    });

    test('suggestions read the same from the aggregate document', () {
      final restored = OrderTrainingData.fromAggregateMap(
        sample().toAggregateMap(),
      );

      final suggestions = restored.suggestionsFor(<String>{'prod_croissant'});

      expect(suggestions['prod_feteer'], 1.0);
    });

    test('an empty or malformed document reads back as empty', () {
      expect(
        OrderTrainingData.fromAggregateMap(<String, dynamic>{}).orderCount,
        0,
      );
      expect(
        OrderTrainingData.fromAggregateMap(<String, dynamic>{
          'orders': <dynamic>[
            <String, dynamic>{'items': <dynamic>[]},
            'nonsense',
          ],
        }).orderCount,
        0,
      );
    });
  });
}

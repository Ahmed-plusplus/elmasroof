import 'package:elmasroof/shared/network/local/sqflite/sqflite_db.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('getIncrementRewardWindowFromDateMilliseconds', () {
    final todayDateMilliseconds =
        DateTime.utc(2026, 12, 9).millisecondsSinceEpoch;
    final millisecondsPerDay = const Duration(days: 1).inMilliseconds;

    List<int> consecutiveDateMilliseconds(int count) => List.generate(
          count,
          (index) => todayDateMilliseconds - index * millisecondsPerDay,
        );

    test('returns bounds for 30 consecutive dates ending today', () {
      final window = SqfliteDB.getIncrementRewardWindowFromDateMilliseconds(
        consecutiveDateMilliseconds(30),
        todayDateMilliseconds,
      );

      expect(window?.$1, DateTime.utc(2026, 11, 10).millisecondsSinceEpoch);
      expect(window?.$2, DateTime.utc(2026, 12, 10).millisecondsSinceEpoch);
    });

    test('does not qualify with only 29 distinct dates', () {
      final window = SqfliteDB.getIncrementRewardWindowFromDateMilliseconds(
        consecutiveDateMilliseconds(29),
        todayDateMilliseconds,
      );

      expect(window, isNull);
    });

    test('duplicate records on a date count only once', () {
      final dates = consecutiveDateMilliseconds(29)
        ..add(todayDateMilliseconds);

      expect(
        SqfliteDB.getIncrementRewardWindowFromDateMilliseconds(
          dates,
          todayDateMilliseconds,
        ),
        isNull,
      );
    });

    test('a missing date breaks the latest 30-date streak', () {
      final missingDateMilliseconds =
          DateTime.utc(2026, 11, 25).millisecondsSinceEpoch;
      final dates = consecutiveDateMilliseconds(31)
        ..remove(missingDateMilliseconds);

      expect(
        SqfliteDB.getIncrementRewardWindowFromDateMilliseconds(
          dates,
          todayDateMilliseconds,
        ),
        isNull,
      );
    });

    test('stale dates do not qualify if today has no daily transaction', () {
      final dates = consecutiveDateMilliseconds(30).skip(1).toList();

      expect(
        SqfliteDB.getIncrementRewardWindowFromDateMilliseconds(
          dates,
          todayDateMilliseconds,
        ),
        isNull,
      );
    });
  });
}
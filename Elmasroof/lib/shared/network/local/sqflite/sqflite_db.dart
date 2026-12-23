import 'package:elmasroof/models/child_expenses_changing_model.dart';
import 'package:elmasroof/shared/enums/currency.dart';
import 'package:elmasroof/shared/enums/transaction_type.dart';
import 'package:elmasroof/shared/network/local/sqflite/transaction_constants.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class SqfliteDB {
  static late Database _database;
  static const String _DATABAS_NAME = 'Elmasroof.db';
  static const int _incrementRewardWindowDays = 30;
  static const int childTransactionPageSize = 50;

  final Database? _databaseOverride;

  SqfliteDB({Database? database}) : _databaseOverride = database;

  Database get _activeDatabase => _databaseOverride ?? _database;

  static Future<Database> createDB() async => _database = await openDatabase(
        join(await getDatabasesPath(), _DATABAS_NAME),
        version: 4,
        onCreate: (database, version) async {
          try {
            await database.execute(_createOperationTable());
          } catch (e) {
            print(e.toString());
          }
        },
        onOpen: (database) {},
        onUpgrade: (database, oldVersion, newVersion) async {
          try {
            if (oldVersion <= 3) {
              await database.execute(
                  'DROP TABLE IF EXISTS ${TransactionConstants.TRANSACTION_TABLE}');
              await database.execute(_createOperationTable());
            }
          } catch (e) {
            print(e.toString());
          }
        },
      );

  static String _createOperationTable() {
    return 'CREATE TABLE ${TransactionConstants.TRANSACTION_TABLE} ('
        '${TransactionConstants.ID_ATTR} INTEGER PRIMARY KEY AUTOINCREMENT,'
        '${TransactionConstants.NAME_ATTR} TEXT,'
        '${TransactionConstants.CURRENCY_ATTR} TEXT,'
        '${TransactionConstants.AMOUNT_ATTR} REAL,'
        '${TransactionConstants.DATE_ATTR} INTEGER,'
        '${TransactionConstants.DESCRIPTION_ATTR} TEXT,'
        '${TransactionConstants.TOTAL_AMOUNT_ATTR} REAL,'
        '${TransactionConstants.TYPE_ATTR} INTEGER'
        ')';
  }

  Future<List<Map<String, dynamic>>> getData(
      String query, List<Object?> args) async {
    return await _database.rawQuery(query, args);
  }

  static (int, int)? getIncrementRewardWindowFromDateMilliseconds(
    List<int> transactionDateMilliseconds,
    int todayDateMilliseconds,
  ) {
    final dateMilliseconds = transactionDateMilliseconds.toSet().toList()
      ..sort((first, second) => second.compareTo(first));

    if (dateMilliseconds.length < _incrementRewardWindowDays ||
        dateMilliseconds.first != todayDateMilliseconds) {
      return null;
    }

    final recentDates =
        dateMilliseconds.take(_incrementRewardWindowDays).toList();
    final millisecondsPerDay = const Duration(days: 1).inMilliseconds;
    for (var index = 1; index < recentDates.length; index++) {
      if (recentDates[index - 1] - recentDates[index] != millisecondsPerDay) {
        return null;
      }
    }

    return (
      recentDates.last,
      recentDates.first + millisecondsPerDay,
    );
  }

  Future<(int, int)?> getDailyIncrementRewardWindow(
    String name,
    Currency currency,
    int todayMilliseconds,
  ) async {
    final today = DateTime.fromMillisecondsSinceEpoch(todayMilliseconds);
    final todayDateMilliseconds =
        DateTime.utc(today.year, today.month, today.day).millisecondsSinceEpoch;
    final firstEligibleDate = DateTime(
      today.year,
      today.month,
      today.day - _incrementRewardWindowDays + 1,
    );
    final rows = await getData(
      'SELECT CAST(strftime(\'%s\', strftime(\'%Y-%m-%d\', '
      '${TransactionConstants.DATE_ATTR} / 1000, \'unixepoch\', \'localtime\')) '
      'AS INTEGER) * 1000 AS local_date_milliseconds '
      'FROM ${TransactionConstants.TRANSACTION_TABLE} '
      'WHERE ${TransactionConstants.NAME_ATTR} = ? AND '
      '${TransactionConstants.CURRENCY_ATTR} = ? AND '
      '${TransactionConstants.TYPE_ATTR} = ? AND '
      '${TransactionConstants.DATE_ATTR} >= ? '
      'GROUP BY local_date_milliseconds '
      'ORDER BY local_date_milliseconds DESC LIMIT $_incrementRewardWindowDays',
      [
        name,
        currency.name,
        TransactionType.dailyTransaction.index,
        firstEligibleDate.millisecondsSinceEpoch,
      ],
    );
    final transactionDateMilliseconds = rows
        .map((row) => (row['local_date_milliseconds'] as num).toInt())
        .toList();
    return getIncrementRewardWindowFromDateMilliseconds(
      transactionDateMilliseconds,
      todayDateMilliseconds,
    );
  }

  Future<ChildExpensesChangingModel> insertChildData(
      ChildExpensesChangingModel child, TransactionType type) async {
    child.id = await _database.transaction((txn) {
      return txn
          .rawInsert('INSERT INTO ${TransactionConstants.TRANSACTION_TABLE} ('
              '${TransactionConstants.NAME_ATTR},'
              '${TransactionConstants.CURRENCY_ATTR},'
              '${TransactionConstants.AMOUNT_ATTR},'
              '${TransactionConstants.DATE_ATTR},'
              '${TransactionConstants.DESCRIPTION_ATTR},'
              '${TransactionConstants.TOTAL_AMOUNT_ATTR},'
              '${TransactionConstants.TYPE_ATTR}'
              ') VALUES ('
              '"${child.name}",'
              '"${child.expenses.$1.name}",'
              '${child.expenses.$2},'
              '${child.dateTime!.millisecondsSinceEpoch},'
              '"${child.description}",'
              '${child.total.$2},'
              '${type.index}'
              ')');
    });
    return child;
  }

  Future<bool> insertDailyTransactionIfMissing(
    ChildExpensesChangingModel child,
  ) async {
    final date = DateTime(
      child.dateTime!.year,
      child.dateTime!.month,
      child.dateTime!.day,
    );
    return _database.transaction((txn) async {
      final existing = await txn.query(
        TransactionConstants.TRANSACTION_TABLE,
        where: '${TransactionConstants.NAME_ATTR} = ? AND '
            '${TransactionConstants.CURRENCY_ATTR} = ? AND '
            '${TransactionConstants.DATE_ATTR} = ? AND '
            '${TransactionConstants.TYPE_ATTR} = ?',
        whereArgs: [
          child.name,
          child.expenses.$1.name,
          date.millisecondsSinceEpoch,
          TransactionType.dailyTransaction.index,
        ],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        return false;
      }

      await txn.insert(TransactionConstants.TRANSACTION_TABLE, {
        TransactionConstants.NAME_ATTR: child.name,
        TransactionConstants.CURRENCY_ATTR: child.expenses.$1.name,
        TransactionConstants.AMOUNT_ATTR: child.expenses.$2,
        TransactionConstants.DATE_ATTR: date.millisecondsSinceEpoch,
        TransactionConstants.DESCRIPTION_ATTR: child.description,
        TransactionConstants.TOTAL_AMOUNT_ATTR: child.total.$2,
        TransactionConstants.TYPE_ATTR: TransactionType.dailyTransaction.index,
      });
      return true;
    });
  }

  Future<List<ChildExpensesChangingModel>> getChildTransactions(
      String name) async {
    List<Map<String, dynamic>> list = await getData(
      'SELECT * FROM "${TransactionConstants.TRANSACTION_TABLE}" WHERE ${TransactionConstants.NAME_ATTR} = ?',
      [name],
    );
    return _mapTransactionRows(list.reversed);
  }

  Future<List<ChildExpensesChangingModel>> getChildTransactionsPage(
    String name, {
    int? beforeDateMilliseconds,
    int? beforeId,
  }) async {
    if ((beforeDateMilliseconds == null) != (beforeId == null)) {
      throw ArgumentError('Both cursor values must be supplied together.');
    }

    final cursorClause = beforeDateMilliseconds == null
        ? ''
        : ' AND (${TransactionConstants.DATE_ATTR} < ? OR '
            '(${TransactionConstants.DATE_ATTR} = ? AND '
            '${TransactionConstants.ID_ATTR} < ?))';
    final arguments = <Object?>[name];
    if (beforeDateMilliseconds != null && beforeId != null) {
      arguments.addAll([
        beforeDateMilliseconds,
        beforeDateMilliseconds,
        beforeId,
      ]);
    }

    final rows = await _activeDatabase.rawQuery(
      'SELECT * FROM "${TransactionConstants.TRANSACTION_TABLE}" '
      'WHERE ${TransactionConstants.NAME_ATTR} = ?$cursorClause '
      'ORDER BY ${TransactionConstants.DATE_ATTR} DESC, '
      '${TransactionConstants.ID_ATTR} DESC '
      'LIMIT $childTransactionPageSize',
      arguments,
    );
    return _mapTransactionRows(rows);
  }

  List<ChildExpensesChangingModel> _mapTransactionRows(
    Iterable<Map<String, dynamic>> rows,
  ) =>
      rows
          .map(
            (map) => ChildExpensesChangingModel(
              id: map[TransactionConstants.ID_ATTR],
              name: map[TransactionConstants.NAME_ATTR],
              expenses: (
                Currency.values
                    .where((currency) =>
                        currency.name ==
                        map[TransactionConstants.CURRENCY_ATTR])
                    .first,
                map[TransactionConstants.AMOUNT_ATTR]
              ),
              dateTime: DateTime.fromMillisecondsSinceEpoch(
                  map[TransactionConstants.DATE_ATTR]),
              description: map[TransactionConstants.DESCRIPTION_ATTR],
              total: (
                Currency.values
                    .where((currency) =>
                        currency.name ==
                        map[TransactionConstants.CURRENCY_ATTR])
                    .first,
                map[TransactionConstants.TOTAL_AMOUNT_ATTR]
              ),
            ),
          )
          .toList();

  Future<double> getCustomTransactionValue(
    String name,
    int fromDateMilliseconds,
    int toExclusiveDateMilliseconds,
    Currency curr,
    bool increaseOnly,
  ) async {
    var result = await getData(
        'SELECT SUM(${TransactionConstants.AMOUNT_ATTR}) FROM "${TransactionConstants.TRANSACTION_TABLE}" WHERE '
        'CAST(strftime(\'%s\', strftime(\'%Y-%m-%d\', ${TransactionConstants.DATE_ATTR} / 1000, \'unixepoch\', \'localtime\')) AS INTEGER) * 1000 >= ? AND '
        'CAST(strftime(\'%s\', strftime(\'%Y-%m-%d\', ${TransactionConstants.DATE_ATTR} / 1000, \'unixepoch\', \'localtime\')) AS INTEGER) * 1000 < ? AND '
        '${TransactionConstants.CURRENCY_ATTR} == ? AND '
        '${TransactionConstants.NAME_ATTR} == ? AND '
        '${(increaseOnly) ? '${TransactionConstants.AMOUNT_ATTR} > 0 AND ' : ''}'
        '${TransactionConstants.TYPE_ATTR} == ${TransactionType.customTransaction.index}',
        [fromDateMilliseconds, toExclusiveDateMilliseconds, curr.name, name]);
    return result[0]['SUM(${TransactionConstants.AMOUNT_ATTR})'] ?? 0.0;
  }

  Future<int> updateDescription(int id, String description) async {
    return await _database.rawUpdate(
      'UPDATE ${TransactionConstants.TRANSACTION_TABLE} SET ${TransactionConstants.DESCRIPTION_ATTR} = ? WHERE ${TransactionConstants.ID_ATTR} = ?',
      [description, id],
    );
  }

  Future<int> removeChild(String name) async {
    return await _database.rawDelete(
      'DELETE FROM ${TransactionConstants.TRANSACTION_TABLE} WHERE ${TransactionConstants.NAME_ATTR} = ?',
      [name],
    );
  }
}

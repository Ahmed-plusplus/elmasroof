import 'package:elmasroof/cubit/history_cubit/history_cubit.dart';
import 'package:elmasroof/cubit/history_cubit/history_states.dart';
import 'package:elmasroof/shared/enums/currency.dart';
import 'package:elmasroof/shared/network/local/sqflite/sqflite_db.dart';
import 'package:elmasroof/shared/network/local/sqflite/transaction_constants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late SqfliteDB sqfliteDB;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          await database.execute(
            'CREATE TABLE ${TransactionConstants.TRANSACTION_TABLE} ('
            '${TransactionConstants.ID_ATTR} INTEGER PRIMARY KEY AUTOINCREMENT,'
            '${TransactionConstants.NAME_ATTR} TEXT,'
            '${TransactionConstants.CURRENCY_ATTR} TEXT,'
            '${TransactionConstants.AMOUNT_ATTR} REAL,'
            '${TransactionConstants.DATE_ATTR} INTEGER,'
            '${TransactionConstants.DESCRIPTION_ATTR} TEXT,'
            '${TransactionConstants.TOTAL_AMOUNT_ATTR} REAL,'
            '${TransactionConstants.TYPE_ATTR} INTEGER)',
          );
        },
      ),
    );
    sqfliteDB = SqfliteDB(database: database);
  });

  tearDown(() => database.close());

  test('pages transactions by descending date and ID without gaps', () async {
    final inserted = <({int id, int date})>[];
    for (var index = 0; index < 125; index++) {
      final date = 1700000000000 + (index % 11) * 1000;
      final id = await database.insert(
        TransactionConstants.TRANSACTION_TABLE,
        {
          TransactionConstants.NAME_ATTR: 'child',
          TransactionConstants.CURRENCY_ATTR: Currency.values.first.name,
          TransactionConstants.AMOUNT_ATTR: 1.0,
          TransactionConstants.DATE_ATTR: date,
          TransactionConstants.DESCRIPTION_ATTR: '',
          TransactionConstants.TOTAL_AMOUNT_ATTR: 1.0,
          TransactionConstants.TYPE_ATTR: 0,
        },
      );
      inserted.add((id: id, date: date));
    }

    final expected = [...inserted]..sort((first, second) {
        final dateOrder = second.date.compareTo(first.date);
        return dateOrder != 0 ? dateOrder : second.id.compareTo(first.id);
      });
    final actualIds = <int>[];
    final pageSizes = <int>[];
    int? cursorDate;
    int? cursorId;

    while (true) {
      final page = await sqfliteDB.getChildTransactionsPage(
        'child',
        beforeDateMilliseconds: cursorDate,
        beforeId: cursorId,
      );
      pageSizes.add(page.length);
      actualIds.addAll(page.map((transaction) => transaction.id!));
      if (page.length < SqfliteDB.childTransactionPageSize) {
        break;
      }

      cursorDate = page.last.dateTime!.millisecondsSinceEpoch;
      cursorId = page.last.id;
    }

    expect(pageSizes, [50, 50, 25]);
    expect(actualIds, expected.map((transaction) => transaction.id).toList());
  });

  test('Cubit loads another page and stops when history is exhausted',
      () async {
    for (var index = 0; index < 51; index++) {
      await database.insert(
        TransactionConstants.TRANSACTION_TABLE,
        {
          TransactionConstants.NAME_ATTR: 'child',
          TransactionConstants.CURRENCY_ATTR: Currency.values.first.name,
          TransactionConstants.AMOUNT_ATTR: 1.0,
          TransactionConstants.DATE_ATTR: 1700000000000 + index,
          TransactionConstants.DESCRIPTION_ATTR: '',
          TransactionConstants.TOTAL_AMOUNT_ATTR: 1.0,
          TransactionConstants.TYPE_ATTR: 0,
        },
      );
    }

    final cubit = HistoryCubit(db: sqfliteDB);
    await cubit.loadInitialTransactions('child');
    expect(cubit.state, isA<HistoryTransactionsState>());
    var state = cubit.state as HistoryTransactionsState;
    expect(state.transactions, hasLength(50));
    expect(state.hasMore, isTrue);

    await cubit.loadMoreTransactions();
    state = cubit.state as HistoryTransactionsState;
    expect(state.transactions, hasLength(51));
    expect(state.hasMore, isFalse);

    await cubit.loadMoreTransactions();
    state = cubit.state as HistoryTransactionsState;
    expect(state.transactions, hasLength(51));
    await cubit.close();
  });
}

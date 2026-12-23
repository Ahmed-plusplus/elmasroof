import 'package:elmasroof/models/child_expenses_changing_model.dart';
import 'package:elmasroof/shared/network/local/sqflite/sqflite_db.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'history_states.dart';

class HistoryCubit extends Cubit<HistoryStates> {
  final SqfliteDB db;
  final List<ChildExpensesChangingModel> _transactions = [];
  String? _childName;
  bool _isLoading = false;
  bool _hasMore = true;
  String? _loadMoreError;

  HistoryCubit({SqfliteDB? db})
      : db = db ?? SqfliteDB(),
        super(HistoryInitialState());

  static HistoryCubit get(context) => BlocProvider.of(context);

  Future<void> loadInitialTransactions(String name) async {
    _childName = name;
    _transactions.clear();
    _hasMore = true;
    _loadMoreError = null;
    _isLoading = true;
    emit(HistoryLoadingState());

    try {
      final page = await db.getChildTransactionsPage(name);
      _transactions.addAll(page);
      _hasMore = page.length == SqfliteDB.childTransactionPageSize;
      _isLoading = false;
      emit(_transactionsState());
    } catch (error) {
      _isLoading = false;
      emit(HistoryLoadFailureState(error));
    }
  }

  Future<void> loadMoreTransactions() async {
    if (_isLoading ||
        !_hasMore ||
        _childName == null ||
        _transactions.isEmpty) {
      return;
    }

    final lastTransaction = _transactions.last;
    final lastDate = lastTransaction.dateTime;
    final lastId = lastTransaction.id;
    if (lastDate == null || lastId == null) {
      return;
    }

    _isLoading = true;
    _loadMoreError = null;
    emit(_transactionsState(isLoadingMore: true));
    try {
      final page = await db.getChildTransactionsPage(
        _childName!,
        beforeDateMilliseconds: lastDate.millisecondsSinceEpoch,
        beforeId: lastId,
      );
      _transactions.addAll(page);
      _hasMore = page.length == SqfliteDB.childTransactionPageSize;
    } catch (error) {
      _loadMoreError = error.toString();
    } finally {
      _isLoading = false;
      emit(_transactionsState());
    }
  }

  void updateDescriptionOfTransaction(int id, String description) {
    db.updateDescription(id, description);
    emit(_transactionsState());
  }

  HistoryTransactionsState _transactionsState({bool isLoadingMore = false}) =>
      HistoryTransactionsState(
        transactions: List.unmodifiable(_transactions),
        isLoadingMore: isLoadingMore,
        hasMore: _hasMore,
        loadMoreError: _loadMoreError,
      );
}

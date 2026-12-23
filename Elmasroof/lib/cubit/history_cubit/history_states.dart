import 'package:elmasroof/models/child_expenses_changing_model.dart';

abstract class HistoryStates {}

class HistoryInitialState extends HistoryStates {}

class HistoryLoadingState extends HistoryStates {}

class HistoryLoadFailureState extends HistoryStates {
  final Object error;

  HistoryLoadFailureState(this.error);
}

class HistoryTransactionsState extends HistoryStates {
  final List<ChildExpensesChangingModel> transactions;
  final bool isLoadingMore;
  final bool hasMore;
  final String? loadMoreError;

  HistoryTransactionsState({
    required this.transactions,
    required this.isLoadingMore,
    required this.hasMore,
    this.loadMoreError,
  });
}

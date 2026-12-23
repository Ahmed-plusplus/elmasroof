import 'package:elmasroof/cubit/history_cubit/history_cubit.dart';
import 'package:elmasroof/cubit/history_cubit/history_states.dart';
import 'package:elmasroof/layouts/ads/interstitial_ad_screen.dart';
import 'package:elmasroof/layouts/alerts/add_description_alert.dart';
import 'package:elmasroof/models/child_expenses_changing_model.dart';
import 'package:elmasroof/shared/components/components.dart';
import 'package:elmasroof/shared/enums/currency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.name});

  final String name;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final ScrollController _scrollController;
  late HistoryCubit cubit;
  InterstitialAdScreen interstitialAdScreen = InterstitialAdScreen();

  @override
  void initState() {
    super.initState();
    cubit = HistoryCubit.get(context);
    _scrollController = ScrollController()..addListener(_onScroll);
    cubit.loadInitialTransactions(widget.name);
    interstitialAdScreen.start();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    interstitialAdScreen.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 300) {
      cubit.loadMoreTransactions();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarWidget(),
      body: BlocBuilder<HistoryCubit, HistoryStates>(
        builder: (context, state) {
          if (state is HistoryLoadingState || state is HistoryInitialState) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state is HistoryLoadFailureState) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('تعذر تحميل سجل المعاملات'),
                  TextButton(
                    onPressed: () => cubit.loadInitialTransactions(widget.name),
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }
          if (state is HistoryTransactionsState) {
            if (state.transactions.isEmpty) {
              return _emptyHistory();
            }
            return _transactionsList(state);
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }

  Widget _emptyHistory() => Center(
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Transform.rotate(
            angle: -0.3,
            child: Text(
              'لا توجد معاملات ل${widget.name}\nحتى الآن',
              style:
                  const TextStyle(fontSize: 28.0, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );

  Widget _transactionsList(HistoryTransactionsState state) => Column(
        children: [
          createTitle(title: 'الإسم: ${widget.name}'),
          const SizedBox(
            height: 10,
          ),
          _header(),
          const SizedBox(
            height: 10,
          ),
          _itemList(state),
        ],
      );

  Widget _header() => Container(
        margin: const EdgeInsets.symmetric(horizontal: 8.0),
        padding: const EdgeInsets.all(8.0),
        decoration: BoxDecoration(
          border: Border.all(),
          borderRadius: BorderRadius.circular(5),
        ),
        child: const Row(
          children: [
            Expanded(
              child: Text(
                'الإجمالى',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SizedBox(
              width: 15,
            ),
            Expanded(
              child: Text(
                'القيمة المتغيرة',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SizedBox(
              width: 5,
            ),
            Expanded(
              child: Text(
                'نوع العملة',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SizedBox(
              width: 60,
            ),
            Expanded(
                child: Text('التاريخ',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            SizedBox(
              width: 40,
            ),
          ],
        ),
      );

  Widget _itemList(HistoryTransactionsState state) => Expanded(
        child: ListView.separated(
          controller: _scrollController,
          itemBuilder: (context, index) {
            if (index >= state.transactions.length) {
              if (state.isLoadingMore) {
                return const Padding(
                  padding: EdgeInsets.all(12.0),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return Center(
                child: TextButton.icon(
                  onPressed: cubit.loadMoreTransactions,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              );
            }

            final transaction = state.transactions[index];
            final dateTime = transaction.dateTime!.toString();
            final date = dateTime.substring(0, dateTime.indexOf(' '));
            final time = dateTime.substring(
              dateTime.indexOf(' ') + 1,
              dateTime.indexOf('.'),
            );
            return _item(
              child: transaction,
              date: date,
              time: time,
              currency: transaction.expenses.$1,
              value: transaction.expenses.$2,
              total: transaction.total,
            );
          },
          separatorBuilder: (context, index) => const SizedBox(height: 2),
          itemCount: state.transactions.length +
              (state.isLoadingMore || state.loadMoreError != null ? 1 : 0),
        ),
      );

  Widget _item(
          {required ChildExpensesChangingModel child,
          required String date,
          required String time,
          required Currency currency,
          required double value,
          required (Currency, double) total}) =>
      InkWell(
        child: GestureDetector(
          onLongPress: () => showAddDescriptionAlert(
              context: context,
              onUpdateDescription: (id, description) =>
                  cubit.updateDescriptionOfTransaction(id, description),
              child: child,
              description: child.description,
              adScreen: interstitialAdScreen),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8.0),
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(),
            ),
            child: Column(
              children: [
                _processDetails(
                  date: date,
                  time: time,
                  currency: currency,
                  value: value,
                  total: child.total.$2,
                ),
                if (child.description.isNotEmpty)
                  _detailsText(child.description),
              ],
            ),
          ),
        ),
      );

  Widget _changeValueText(double value) => Text(
        value >= 0 ? '+${value}' : '${value}',
        textAlign: TextAlign.start,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: value >= 0 ? Colors.green : Colors.red,
        ),
      );

  Widget _totalText(double total) => Text(
        '${total}',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
        ),
      );

  Widget _detailsText(String description) => Container(
        margin: const EdgeInsets.only(top: 8.0),
        padding: const EdgeInsets.symmetric(horizontal: 8.0),
        child: Row(
          children: [
            const Text(
              'التفاصيل: ',
              textAlign: TextAlign.start,
              style: TextStyle(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              description,
            ),
          ],
        ),
      );

  Widget _processDetails({
    required String date,
    required String time,
    required Currency currency,
    required double value,
    required double total,
  }) =>
      Row(
        children: [
          Expanded(
            child: _totalText(total),
          ),
          const SizedBox(
            width: 15,
          ),
          Expanded(child: _changeValueText(value)),
          const SizedBox(
            width: 15,
          ),
          SvgPicture.asset(
            currency.icon,
            width: 22,
            height: 22,
          ),
          const SizedBox(
            width: 35,
          ),
          Text(
            time,
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(
            width: 5,
          ),
          Text(
            date,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      );
}

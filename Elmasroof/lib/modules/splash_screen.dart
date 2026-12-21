import 'package:elmasroof/models/child_expenses_changing_model.dart';
import 'package:elmasroof/models/child_model.dart';
import 'package:elmasroof/models/reward_data_model.dart';
import 'package:elmasroof/modules/create_password_screen.dart';
import 'package:elmasroof/modules/enter_password_screen.dart';
import 'package:elmasroof/shared/biometric_availability.dart';
import 'package:elmasroof/shared/components/value_listenable.dart';
import 'package:elmasroof/shared/enums/currency.dart';
import 'package:elmasroof/shared/enums/reward.dart';
import 'package:elmasroof/shared/extensions/date_time_extension.dart';
import 'package:elmasroof/shared/network/local/hive/hive_storage.dart';
import 'package:elmasroof/shared/network/local/shared_preferences/shared_manager.dart';
import 'package:elmasroof/shared/network/local/sqflite/sqflite_db.dart';
import 'package:elmasroof/shared/network/remote/firebase/firebase_handler.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:lottie/lottie.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  BiometricAvailability availability = BiometricAvailability.instance;

  @override
  void initState() {
    super.initState();
    LocalAuthentication auth = LocalAuthentication();

    Future.delayed(
        const Duration(seconds: 5),
        () => Future.wait([
              auth.isDeviceSupported(),
              auth.getAvailableBiometrics(),
              _handleIncrementalExpenses(),
            ]).then((list) {
              availability.isSupported = list[0] as bool;
              availability.availableBiometric = list[1] as List<BiometricType>;
              print('is supported: ${availability.isSupported}');
              print('available: ${availability.availableBiometric}');
              _navigateScreen();
            }));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Lottie.asset('assets/jsons/fake_3d_vector_coin.json'),
          const SizedBox(
            height: 20,
          ),
          const Text(
            'Elmasroof',
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
          ),
          const SizedBox(
            height: 10,
          ),
          const Text(
            'Manage your children\'s expenses',
            style: TextStyle(fontSize: 20, color: Colors.grey),
          )
        ],
      ),
    );
  }

  void _navigateScreen() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (context) =>
          (SharedManager.getData(key: SharedManager.LOGIN_PASSWORD) == null)
              ? const CreatePasswordScreen()
              : const EnterPasswordScreen(),
    ));
  }

  Future<void> _handleIncrementalExpenses() async {
    var currentDate = DateTime.now().dateOnly();
    var lastDateAsString =
        SharedManager.getData(key: SharedManager.LAST_DATE) as String?;
    final uid = SharedManager.getData(key: SharedManager.USER_ID) ?? '';
    try {
      if (uid.isNotEmpty &&
          !await FirebaseHandler.instance.synchronizeChildren(uid)) {
        print('Unable to synchronize child data before daily increments');
      }
    } catch (e) {
      print('Unable to synchronize child data before daily increments: $e');
    }
    if (lastDateAsString == null) {
      lastDateAsString = currentDate.toIso8601String();
      await SharedManager.putData(
          key: SharedManager.LAST_DATE, value: lastDateAsString);
    }
    var lastDate = DateTime.parse(lastDateAsString);
    if (lastDate.isBefore(currentDate)) {
      int numberOfDays = currentDate.difference(lastDate).inDays;
      try {
        await _increaseExpenses(today: currentDate, days: numberOfDays);
        await SharedManager.putData(
            key: SharedManager.LAST_DATE, value: currentDate.toIso8601String());
      } catch (e) {
        print('Unable to process daily increments: $e');
      }
    }
    var nextDate = currentDate.add(Duration(days: 1));
    var delay = nextDate.difference(DateTime.now());
    _startNewDay(delay);
  }

  Future<void> _increaseExpenses(
      {required DateTime today, int days = 1}) async {
    HiveStorage hiveStorage = HiveStorage();
    SqfliteDB db = SqfliteDB();
    final uid = SharedManager.getData(key: SharedManager.USER_ID) ?? '';
    var list = hiveStorage.getKeys();
    for (var el in list) {
      var child = hiveStorage.get(el);
      if (child == null) {
        continue;
      }
      for (var curr in Currency.values) {
        await _handleIncrement(child, curr, days, today, db);
      }
      if (child.punishmentUntil != null &&
          today.isAfter(child.punishmentUntil!)) {
        final punishment =
            await FirebaseHandler.instance.clearExpiredPunishment(
          uid,
          child,
          today,
        );
        if (punishment == null || !punishment.success) {
          throw StateError(
              'Unable to clear expired punishment for ${child.name}');
        }
        child.punishmentUntil = punishment.punishmentUntil;
      }
      await hiveStorage.put(el, child);
      if (!await FirebaseHandler.instance.updateChildRewards(uid, child)) {
        throw StateError('Unable to synchronize rewards for ${child.name}');
      }
    }
    if (uid.isNotEmpty &&
        !await FirebaseHandler.instance.synchronizeChildren(uid)) {
      throw StateError('Unable to finalize child synchronization');
    }
    ListenOnValue.expensesNotifier.value++;
  }

  void _setReward1(ChildModel child, Currency curr, double trans) {
    if (trans < 0) {
      double percentage = (-trans) / (child.increment[curr]! * 30);
      if (percentage >= 0.1) {
        _setReward(child, Reward.goodBeginning);
      }
      if (percentage >= 0.25) {
        _setReward(child, Reward.strong);
      }
      if (percentage >= (1.0 / 3)) {
        _setReward(child, Reward.star);
      }
      if (percentage >= 0.5) {
        _setReward(child, Reward.shiny);
      }
      //TODO:: if the increasing >= decreasing then give the best reward of saving
    } else {
      _setReward(child, Reward.goodBeginning);
      _setReward(child, Reward.strong);
      _setReward(child, Reward.star);
      _setReward(child, Reward.shiny);
    }
  }

  void _setReward2(ChildModel child, Currency curr, double increaseTrans) {
    double percentage = increaseTrans / (child.increment[curr]! * 30);
    if (percentage >= 0.5) {
      _setReward(child, Reward.dreamer);
    }
    if (percentage >= 0.8) {
      _setReward(child, Reward.ambitious);
    }
    if (percentage >= 1) {
      _setReward(child, Reward.hero);
    }
    if (percentage >= 2) {
      _setReward(child, Reward.legend);
    }
  }

  void _setReward3(ChildModel child, Currency curr) {
    if ((child.expenses[curr] ?? 0) >= 100) {
      _setReward(child, Reward.bronze);
    }
    if ((child.expenses[curr] ?? 0) >= 1000) {
      _setReward(child, Reward.silver);
    }
    if ((child.expenses[curr] ?? 0) >= 10000) {
      _setReward(child, Reward.golden);
    }
    if ((child.expenses[curr] ?? 0) >= 100000) {
      _setReward(child, Reward.diamond);
    }
    if ((child.expenses[curr] ?? 0) >= 1000000) {
      _setReward(child, Reward.master);
    }
  }

  void _setReward(ChildModel child, Reward reward) {
    if (child.rewards[reward] == null) {
      child.rewards[reward] = RewardDataModel(
          SharedManager.getData(key: SharedManager.getRewardId(reward)) ?? 0.0,
          true,
          false);
    } else {
      child.rewards[reward]!.isTaken = true;
    }
  }

  Future<void> _storeIncrement(
    SqfliteDB db,
    ChildModel child,
    Currency currency,
    DateTime day,
    double amount,
    double total,
  ) async {
    await db.insertDailyTransactionIfMissing(
      ChildExpensesChangingModel(
        name: child.name,
        expenses: (currency, amount),
        total: (currency, total),
        dateTime: day,
        description: 'زيادة يومية',
      ),
    );
  }

  void _startNewDay(Duration delay) {
    Future.delayed(delay, () async {
      final today = DateTime.now().dateOnly();
      final lastDate = DateTime.tryParse(
        SharedManager.getData(key: SharedManager.LAST_DATE) as String? ?? '',
      );
      if (lastDate != null && lastDate.isBefore(today)) {
        final days = today.difference(lastDate).inDays;
        try {
          await _increaseExpenses(today: today, days: days);
          await SharedManager.putData(
            key: SharedManager.LAST_DATE,
            value: today.toIso8601String(),
          );
        } catch (e) {
          print('Unable to process daily increments: $e');
        }
      }
      _startNewDay(Duration(days: 1));
    });
  }

  Future<void> _handleIncrement(ChildModel child, Currency curr, int days,
      DateTime today, SqfliteDB db) async {
    final uid = SharedManager.getData(key: SharedManager.USER_ID) ?? '';
    final firstDay = today.subtract(Duration(days: days - 1));
    for (var offset = 0; offset < days; offset++) {
      final day = firstDay.add(Duration(days: offset));
      final result = await FirebaseHandler.instance.applyDailyIncrementOnce(
        uid,
        child,
        curr.id,
        day,
      );
      if (result == null) {
        throw StateError('Unable to apply daily increment for ${child.name}');
      }

      child.expenses[curr] = result.expenses;
      child.punishmentUntil = result.punishmentUntil;
      if (result.incremented) {
        await _storeIncrement(
          db,
          child,
          curr,
          day,
          result.amount,
          result.total,
        );
      }
    }
    if ((child.increment[curr] ?? 0) > 0 &&
        (child.punishmentUntil == null ||
            today.isAfter(child.punishmentUntil!))) {
      final rewardWindow = await db.getDailyIncrementRewardWindow(
        child.name,
        curr,
        today.millisecondsSinceEpoch,
      );
      if (rewardWindow != null) {
        final trans = await db.getCustomTransactionValue(
          child.name,
          rewardWindow.$1,
          rewardWindow.$2,
          curr,
          false,
        );
        _setReward1(child, curr, trans);
        final increaseTrans = await db.getCustomTransactionValue(
          child.name,
          rewardWindow.$1,
          rewardWindow.$2,
          curr,
          true,
        );
        _setReward2(child, curr, increaseTrans);
      }
    }
    _setReward3(child, curr);
  }
}

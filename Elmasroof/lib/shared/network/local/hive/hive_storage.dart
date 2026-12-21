import 'package:elmasroof/models/child_model.dart';
import 'package:elmasroof/models/reward_data_model.dart';
import 'package:elmasroof/shared/enums/reward.dart';
import 'package:elmasroof/shared/enums/currency.dart';
import 'package:hive_flutter/hive_flutter.dart';

class HiveStorage {
  static const ELMASROOF = 'Elmasroof';
  static const ELMASROOF_ONLINE = 'ElmasroofOnline';

  static late Box<ChildModel> _box;
  static late Box<ChildModel> _onlineBox;

  static Future<void> getInstance() async {
    Hive.registerAdapter(CurrencyAdapter());
    Hive.registerAdapter(RewardAdapter());
    Hive.registerAdapter(RewardDataModelAdapter());
    Hive.registerAdapter(ChildModelAdapter());

    _box = await Hive.openBox<ChildModel>(ELMASROOF);
    _onlineBox = await Hive.openBox<ChildModel>(ELMASROOF_ONLINE);
  }

  List getKeys() => _box.toMap().keys.toList();

  Future<void> put(dynamic key, ChildModel value) async =>
      await _box.put(key, value);

  Future<void> putOnline(dynamic key, ChildModel value) async =>
      await _onlineBox.put(key, value);

  Future<void> removeOnline(dynamic key) async => await _onlineBox.delete(key);

  ChildModel? get(dynamic key) => _box.get(key);

  ChildModel? getOnline(dynamic key) => _onlineBox.get(key);

  List<ChildModel>? getAll() => _box.values.toList();

  List<ChildModel>? getAllOnline() => _onlineBox.values.toList();

  void remove(dynamic key) => _box.delete(key);

  Future<void> removeAll() async => await _box.clear();

  Future<void> removeAllOnline() async => await _onlineBox.clear();
}

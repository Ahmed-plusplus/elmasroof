import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:elmasroof/cubit/home_cubit/home_cubit.dart';
import 'package:elmasroof/models/child_expenses_changing_model.dart';
import 'package:elmasroof/models/child_model.dart';
import 'package:elmasroof/models/setting_sync_operation.dart';
import 'package:elmasroof/models/user_model.dart';
import 'package:elmasroof/shared/enums/reward.dart';
import 'package:elmasroof/shared/network/local/hive/hive_storage.dart';
import 'package:elmasroof/shared/network/local/shared_preferences/shared_manager.dart';

class FirebaseHandler {
  FirebaseHandler._();

  static final FirebaseHandler instance = FirebaseHandler._();

  final _root = FirebaseFirestore.instance.collection('users');

  Future<bool> addNewUser(UserModel user) async {
    String? uid = SharedManager.getData(key: SharedManager.USER_ID);
    if (uid == null) {
      return false;
    }
    try {
      await _root.doc(uid).set({
        'parentType': user.parentType,
        'lastUpdate': user.lastUpdate.toIso8601String(),
      });
      user.children.forEach((child) async => await _root
              .doc(uid)
              .collection('children')
              .doc(child.name)
              .set(child.toMap())
          //TODO:: doc(child.name).collection('db').doc(trans.date).set(trans.toMap())
          );
      await setRewards(uid);
      return true;
    } catch (e) {
      print('Error adding new user: $e');
      return false;
    }
  }

  Future<UserModel?> getUser(String uid) async {
    if (uid.isEmpty) {
      return null;
    }
    try {
      final doc = await _root.doc(uid).get();

      if (doc.exists) {
        final data = doc.data()!;
        final childrenCollection =
            await _root.doc(uid).collection('children').get();
        await getRewards(uid);
        return UserModel(
          uid: uid,
          parentType: data['parentType'],
          lastUpdate: DateTime.parse(data['lastUpdate']),
          children: childrenCollection.docs.map((childDoc) {
            final childData = childDoc.data();
            //TODO:: childTransactions = childDoc.reference.collection('db').get();
            return ChildModel.fromJson(childData);
          }).toList(),
        );
      } else {
        return null;
      }
    } catch (e) {
      print('Error getting user: $e');
      return null;
    }
  }

  Future<bool> synchronizeChildren(String uid) async {
    final user = await getUser(uid);
    if (user == null) {
      return false;
    }

    final storage = HiveStorage();
    final remoteChildren = {
      for (final child in user.children) child.name: child,
    };

    for (final remote in user.children) {
      final local = storage.get(remote.name);
      final baseline = storage.getOnline(remote.name);
      if (local == null && baseline != null) {
        if (!await removeChild(uid, remote.name)) {
          return false;
        }
        if (remote.otherParentId != null &&
            !await removeChild(remote.otherParentId!, remote.name)) {
          return false;
        }
        continue;
      }
      if (local == null || baseline == null) {
        await storage.put(remote.name, remote);
        await storage.putOnline(remote.name, remote);
        continue;
      }

      final merged = _mergeChild(baseline, local, remote);
      await storage.put(merged.name, merged);
      if (_deepEquals(merged.toMap(), remote.toMap())) {
        await storage.putOnline(remote.name, remote);
      } else if (!await updateChild(uid, merged)) {
        return false;
      }
    }

    for (final key in storage.getKeys()) {
      final name = key.toString();
      if (remoteChildren.containsKey(name)) {
        continue;
      }

      final local = storage.get(name);
      if (local == null) {
        continue;
      }
      final baseline = storage.getOnline(name);
      if (baseline == null || !_deepEquals(local.toMap(), baseline.toMap())) {
        if (!await updateChild(uid, local)) {
          return false;
        }
      } else {
        storage.remove(name);
        await storage.removeOnline(name);
      }
    }

    return true;
  }

  Future<ChildModel?> synchronizeRemoteChild(
      String uid, ChildModel remote) async {
    final storage = HiveStorage();
    final local = storage.get(remote.name);
    final baseline = storage.getOnline(remote.name);

    if (local == null && baseline != null) {
      if (!await removeChild(uid, remote.name)) {
        return null;
      }
      if (remote.otherParentId != null &&
          !await removeChild(remote.otherParentId!, remote.name)) {
        return null;
      }
      return null;
    }
    if (local == null || baseline == null) {
      await storage.put(remote.name, remote);
      await storage.putOnline(remote.name, remote);
      return remote;
    }

    final merged = _mergeChild(baseline, local, remote);
    await storage.put(merged.name, merged);
    if (_deepEquals(merged.toMap(), remote.toMap())) {
      await storage.putOnline(remote.name, remote);
      return merged;
    }
    return await updateChild(uid, merged) ? merged : null;
  }

  ChildModel _mergeChild(
    ChildModel baseline,
    ChildModel local,
    ChildModel remote,
  ) {
    final baselineMap = baseline.toMap();
    final localMap = local.toMap();
    final remoteMap = remote.toMap();
    final merged = <String, dynamic>{};

    for (final key in baselineMap.keys) {
      final baselineValue = baselineMap[key];
      final localValue = localMap[key];
      final remoteValue = remoteMap[key];
      if (baselineValue is Map && localValue is Map && remoteValue is Map) {
        merged[key] = _mergeMap(
          Map<String, dynamic>.from(baselineValue),
          Map<String, dynamic>.from(localValue),
          Map<String, dynamic>.from(remoteValue),
          sumConflictingNumbers: key == 'expenses',
        );
      } else {
        merged[key] = _chooseValue(baselineValue, localValue, remoteValue);
      }
    }

    return ChildModel.fromJson(merged);
  }

  Map<String, dynamic> _mergeMap(
    Map<String, dynamic> baseline,
    Map<String, dynamic> local,
    Map<String, dynamic> remote, {
    required bool sumConflictingNumbers,
  }) {
    final missing = Object();
    final merged = <String, dynamic>{};
    final keys = <String>{...baseline.keys, ...local.keys, ...remote.keys};

    for (final key in keys) {
      final baseValue = baseline.containsKey(key) ? baseline[key] : missing;
      final localValue = local.containsKey(key) ? local[key] : missing;
      final remoteValue = remote.containsKey(key) ? remote[key] : missing;
      final value = _chooseValue(baseValue, localValue, remoteValue);

      if (identical(value, missing)) {
        continue;
      }
      if (sumConflictingNumbers &&
          baseValue is num &&
          localValue is num &&
          remoteValue is num &&
          !_deepEquals(localValue, baseValue) &&
          !_deepEquals(remoteValue, baseValue) &&
          !_deepEquals(localValue, remoteValue)) {
        merged[key] = localValue + remoteValue - baseValue;
      } else {
        merged[key] = value;
      }
    }

    return merged;
  }

  dynamic _chooseValue(dynamic baseline, dynamic local, dynamic remote) {
    if (_deepEquals(local, baseline)) {
      return remote;
    }
    if (_deepEquals(remote, baseline) || _deepEquals(local, remote)) {
      return local;
    }
    return remote;
  }

  bool _deepEquals(dynamic first, dynamic second) {
    if (identical(first, second)) {
      return true;
    }
    if (first is Map && second is Map) {
      if (first.length != second.length) {
        return false;
      }
      for (final key in first.keys) {
        if (!second.containsKey(key) || !_deepEquals(first[key], second[key])) {
          return false;
        }
      }
      return true;
    }
    if (first is List && second is List) {
      if (first.length != second.length) {
        return false;
      }
      for (var index = 0; index < first.length; index++) {
        if (!_deepEquals(first[index], second[index])) {
          return false;
        }
      }
      return true;
    }
    return first == second;
  }

  Future<bool> removeAllData(String uid) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      final childrenCollection =
          await _root.doc(uid).collection('children').get();
      for (var childDoc in childrenCollection.docs) {
        await childDoc.reference.delete();
      }
      await _root.doc(uid).delete();
      return true;
    } catch (e) {
      print('Error removing all data: $e');
      return false;
    }
  }

  Future<bool> linkParents(
      String uid, String otherParentId, List<ChildModel> children) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      DateTime now = DateTime.now();
      for (var child in children) {
        await _root
            .doc(uid)
            .collection('children')
            .doc(child.name)
            .set(child.toMap());
        await _root
            .doc(otherParentId)
            .collection('children')
            .doc(child.name)
            .set(child.toMap());
        await _root
            .doc(otherParentId)
            .collection('children')
            .doc(child.name)
            .update({'otherParentId': uid});
      }
      int currentParent =
          SharedManager.getData(key: SharedManager.PARENT_TYPE) ?? 0;
      if (currentParent == 0) {
        await setRewards(otherParentId);
      } else {
        await getRewards(uid);
      }
      await _root.doc(uid).update({
        'lastUpdate': now.toIso8601String(),
      });
      await _root.doc(otherParentId).update({
        'lastUpdate': now.toIso8601String(),
      });
      return true;
    } catch (e) {
      print('Error linking parents: $e');
      return false;
    }
  }

  Future<bool> unlinkChild(String uid, ChildModel child) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      String otherParentId = child.otherParentId!;
      child.otherParentId = null;
      await _root
          .doc(uid)
          .collection('children')
          .doc(child.name)
          .set(child.toMap());
      await _root
          .doc(otherParentId)
          .collection('children')
          .doc(child.name)
          .set(child.toMap());
      return true;
    } catch (e) {
      print('Error unlinking child: $e');
      return false;
    }
  }

  Future<bool> addNewChild(String uid, ChildModel child) async {
    return await updateChild(uid, child);
  }

  Future<bool> updateChild(String uid, ChildModel child) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      DateTime now = DateTime.now();
      await _root
          .doc(uid)
          .collection('children')
          .doc(child.name)
          .set(child.toMap());
      await _root.doc(uid).update({
        'lastUpdate': now.toIso8601String(),
      });
      if (child.otherParentId != null) {
        await _root
            .doc(child.otherParentId!)
            .collection('children')
            .doc(child.name)
            .set(child.toMap());
        await _root
            .doc(child.otherParentId!)
            .collection('children')
            .doc(child.name)
            .update({'otherParentId': uid});
        await _root.doc(child.otherParentId!).update({
          'lastUpdate': now.toIso8601String(),
        });
      }
      await HiveStorage().putOnline(child.name, child);
      return true;
    } catch (e) {
      print('Error updating child expenses: $e');
      return false;
    }
  }

  Future<
      ({
        bool claimed,
        bool incremented,
        double amount,
        double expenses,
        double total,
        DateTime? punishmentUntil
      })?> applyDailyIncrementOnce(
    String uid,
    ChildModel child,
    int currencyId,
    DateTime date,
  ) async {
    if (uid.isEmpty) {
      return null;
    }

    final day = DateTime(date.year, date.month, date.day);
    final dayKey = '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    final linkedUid = child.otherParentId;
    final ownerIds = <String>{uid, if (linkedUid != null) linkedUid}.toList()
      ..sort();
    final markerRef = _root
        .doc(ownerIds.first)
        .collection('dailyAccruals')
        .doc('${Uri.encodeComponent(child.name)}_${currencyId}_$dayKey');
    final sourceRef = _root.doc(uid).collection('children').doc(child.name);
    final linkedRef = linkedUid == null
        ? null
        : _root.doc(linkedUid).collection('children').doc(child.name);

    try {
      final result =
          await FirebaseFirestore.instance.runTransaction((transaction) async {
        final marker = await transaction.get(markerRef);
        final source = await transaction.get(sourceRef);
        final linked =
            linkedRef == null ? null : await transaction.get(linkedRef);
        if (!source.exists) {
          return null;
        }

        final sourceData = source.data();
        if (sourceData == null) {
          return null;
        }
        final sourceExpenses = Map<String, dynamic>.from(
          sourceData['expenses'] as Map? ?? const {},
        );
        final currencyKey = currencyId.toString();
        final currentExpenses =
            (sourceExpenses[currencyKey] as num?)?.toDouble() ?? 0.0;
        final sourcePunishment =
            _parseStoredDate(sourceData['punishmentUntil']);

        if (marker.exists) {
          final markerData = marker.data() ?? const <String, dynamic>{};
          return (
            claimed: false,
            incremented: markerData['incremented'] == true,
            amount: (markerData['amount'] as num?)?.toDouble() ?? 0.0,
            expenses: currentExpenses,
            total: (markerData['total'] as num?)?.toDouble() ?? currentExpenses,
            punishmentUntil: sourcePunishment,
          );
        }

        final increments = Map<String, dynamic>.from(
          sourceData['increment'] as Map? ?? const {},
        );
        final increment = (increments[currencyKey] as num?)?.toDouble() ?? 0.0;
        final isPunished = sourcePunishment != null &&
            !day.isAfter(DateTime(
              sourcePunishment.year,
              sourcePunishment.month,
              sourcePunishment.day,
            ));
        final appliedAmount = isPunished ? 0.0 : increment;
        final total = currentExpenses + appliedAmount;
        sourceExpenses[currencyKey] = total;
        final nextPunishment = sourceData['punishmentUntil'];

        transaction.set(
            sourceRef,
            {
              'expenses': sourceExpenses,
              'punishmentUntil': nextPunishment,
            },
            SetOptions(merge: true));
        if (linkedRef != null && linked != null && linked.exists) {
          transaction.set(
              linkedRef,
              {
                'expenses': sourceExpenses,
                'punishmentUntil': nextPunishment,
              },
              SetOptions(merge: true));
        }

        final now = DateTime.now().toIso8601String();
        transaction.set(markerRef, {
          'childName': child.name,
          'currencyId': currencyId,
          'date': dayKey,
          'incremented': appliedAmount > 0,
          'amount': appliedAmount,
          'total': total,
          'appliedAt': FieldValue.serverTimestamp(),
        });
        transaction.update(_root.doc(uid), {'lastUpdate': now});
        if (linkedUid != null) {
          transaction.update(_root.doc(linkedUid), {'lastUpdate': now});
        }

        return (
          claimed: true,
          incremented: appliedAmount > 0,
          amount: appliedAmount,
          expenses: total,
          total: total,
          punishmentUntil:
              nextPunishment == null ? null : _parseStoredDate(nextPunishment),
        );
      });
      return result;
    } catch (e) {
      print('Error applying daily increment: $e');
      return null;
    }
  }

  Future<bool> updateChildRewards(String uid, ChildModel child) async {
    if (uid.isEmpty) {
      return false;
    }

    final sourceRef = _root.doc(uid).collection('children').doc(child.name);
    final linkedRef = child.otherParentId == null
        ? null
        : _root
            .doc(child.otherParentId!)
            .collection('children')
            .doc(child.name);
    try {
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final source = await transaction.get(sourceRef);
        final linked =
            linkedRef == null ? null : await transaction.get(linkedRef);
        if (!source.exists) {
          return;
        }

        Map<String, dynamic> mergeRewards(Map<String, dynamic>? existing) {
          final rewards = Map<String, dynamic>.from(existing ?? const {});
          for (final entry in child.rewards.entries) {
            final key = entry.key.id.toString();
            final current = Map<String, dynamic>.from(
              rewards[key] as Map? ?? const {},
            );
            final local = entry.value.toMap();
            rewards[key] = {
              'value': local['value'],
              'isTaken': current['isTaken'] == true || local['isTaken'] == true,
              'isShowed':
                  current['isShowed'] == true || local['isShowed'] == true,
            };
          }
          return rewards;
        }

        transaction.set(
            sourceRef,
            {
              'rewards': mergeRewards(
                  source.data()?['rewards'] as Map<String, dynamic>?),
            },
            SetOptions(merge: true));
        if (linked != null && linked.exists) {
          transaction.set(
              linkedRef!,
              {
                'rewards': mergeRewards(
                    linked.data()?['rewards'] as Map<String, dynamic>?),
              },
              SetOptions(merge: true));
        }
      });

      return true;
    } catch (e) {
      print('Error updating child rewards: $e');
      return false;
    }
  }

  Future<({bool success, DateTime? punishmentUntil})?> clearExpiredPunishment(
    String uid,
    ChildModel child,
    DateTime today,
  ) async {
    if (uid.isEmpty) {
      return null;
    }

    final sourceRef = _root.doc(uid).collection('children').doc(child.name);
    final linkedRef = child.otherParentId == null
        ? null
        : _root
            .doc(child.otherParentId!)
            .collection('children')
            .doc(child.name);
    try {
      final result =
          await FirebaseFirestore.instance.runTransaction((transaction) async {
        final source = await transaction.get(sourceRef);
        final linked =
            linkedRef == null ? null : await transaction.get(linkedRef);
        if (!source.exists) {
          return null;
        }

        final currentPunishment =
            _parseStoredDate(source.data()?['punishmentUntil']);
        if (currentPunishment == null ||
            !DateTime(today.year, today.month, today.day).isAfter(DateTime(
              currentPunishment.year,
              currentPunishment.month,
              currentPunishment.day,
            ))) {
          return (success: true, punishmentUntil: currentPunishment);
        }

        transaction.set(
            sourceRef, {'punishmentUntil': null}, SetOptions(merge: true));
        if (linkedRef != null && linked?.exists == true) {
          transaction.set(
              linkedRef, {'punishmentUntil': null}, SetOptions(merge: true));
        }
        final now = DateTime.now().toIso8601String();
        transaction.update(_root.doc(uid), {'lastUpdate': now});
        if (child.otherParentId != null) {
          transaction
              .update(_root.doc(child.otherParentId!), {'lastUpdate': now});
        }
        return (success: true, punishmentUntil: null);
      });

      return result;
    } catch (e) {
      print('Error clearing expired punishment: $e');
      return null;
    }
  }

  DateTime? _parseStoredDate(dynamic value) {
    if (value is DateTime) {
      return value;
    }
    if (value is String) {
      return DateTime.tryParse(value);
    }
    if (value is Timestamp) {
      return value.toDate();
    }
    return null;
  }

  Future<bool> removeChild(String uid, String childName) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      DateTime now = DateTime.now();
      await _root.doc(uid).collection('children').doc(childName).delete();
      await _root.doc(uid).update({
        'lastUpdate': now.toIso8601String(),
      });
      await HiveStorage().removeOnline(childName);
      return true;
    } catch (e) {
      print('Error removing child: $e');
      return false;
    }
  }

  Future<void> listenToChildChanges(HomeCubit cubit, String uid) async {
    if (uid.isEmpty) {
      return;
    }
    try {
      _root
          .doc(uid)
          .collection('children')
          .snapshots()
          .listen((snapshot) async {
        DateTime now = DateTime.now();
        for (var change in snapshot.docChanges) {
          if (change.doc.reference.parent.parent?.id != uid) {
            continue;
          }
          if (change.type == DocumentChangeType.modified ||
              change.type == DocumentChangeType.added) {
            final childData = change.doc.data();
            if (childData != null) {
              final child = ChildModel.fromJson(childData);
              final synchronized = await synchronizeRemoteChild(uid, child);
              if (synchronized != null) {
                await cubit.updateChildFromFirebase(synchronized);
              }
              _root.doc(uid).update({
                'lastUpdate': now.toIso8601String(),
              });
            }
          } else {
            final childName = change.doc.id;
            await cubit.removeChildFromFirebase(childName);
            _root.doc(uid).update({
              'lastUpdate': now.toIso8601String(),
            });
          }
        }
      });
    } catch (e) {
      print('Error listening to child changes: $e');
    }
  }

  Future<bool> setRewards(String uid) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      int currentParent =
          SharedManager.getData(key: SharedManager.PARENT_TYPE) ?? 0;
      Set<String>? parentIds = HiveStorage()
          .getAll()
          ?.where((child) => child.otherParentId != null)
          .map((child) => child.otherParentId!)
          .toSet();
      Reward.values.forEach((reward) async {
        await _root
            .doc(uid)
            .collection('rewards')
            .doc(reward.id.toString())
            .set({
          'value':
              SharedManager.getData(key: SharedManager.getRewardId(reward)) ??
                  0.0
        });
        if (currentParent == 0) {
          parentIds?.forEach((id) async => await _root
                  .doc(id)
                  .collection('rewards')
                  .doc(reward.id.toString())
                  .set({
                'value': SharedManager.getData(
                        key: SharedManager.getRewardId(reward)) ??
                    0.0
              }));
        }
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> getRewards(String uid) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      Reward.values.forEach((reward) async {
        final rewardsDoc = await _root
            .doc(uid)
            .collection('rewards')
            .doc(reward.id.toString())
            .get();
        if (rewardsDoc.exists) {
          await SharedManager.putData(
              key: SharedManager.getRewardId(reward),
              value: rewardsDoc.data()!);
        }
      });
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<bool> applyChildSettingOperation(
      SettingSyncOperation operation) async {
    if (operation.sourceUid.isEmpty || operation.linkedUid.isEmpty) {
      return false;
    }

    final sourceChildRef = _root
        .doc(operation.sourceUid)
        .collection('children')
        .doc(operation.childName);
    final linkedChildRef = _root
        .doc(operation.linkedUid)
        .collection('children')
        .doc(operation.childName);

    try {
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final sourceChild = await transaction.get(sourceChildRef);
        final linkedChild = await transaction.get(linkedChildRef);

        if (!sourceChild.exists) {
          return;
        }

        final sourceData = sourceChild.data();
        final linkedData = linkedChild.exists ? linkedChild.data() : null;
        if (sourceData == null) {
          return;
        }

        final operationData = operation.toMap();
        operationData['appliedAt'] = FieldValue.serverTimestamp();

        Map<String, dynamic> sourceUpdate = {};
        Map<String, dynamic> linkedUpdate = {};

        if (operation.settingType == 'increment') {
          final increment = Map<String, dynamic>.from(
            (sourceData['increment'] as Map<String, dynamic>? ?? const {}),
          );
          increment[operation.currencyId.toString()] = operation.incrementValue;
          sourceUpdate['increment'] = increment;

          if (linkedData != null) {
            final linkedIncrement = Map<String, dynamic>.from(
              (linkedData['increment'] as Map<String, dynamic>? ?? const {}),
            );
            linkedIncrement[operation.currencyId.toString()] =
                operation.incrementValue;
            linkedUpdate['increment'] = linkedIncrement;
          }
        } else if (operation.settingType == 'punishment') {
          sourceUpdate['punishmentUntil'] = operation.punishmentUntilIso;
          linkedUpdate['punishmentUntil'] = operation.punishmentUntilIso;
        } else {
          return;
        }

        transaction.set(sourceChildRef, sourceUpdate, SetOptions(merge: true));
        if (linkedChild.exists) {
          transaction.set(
              linkedChildRef, linkedUpdate, SetOptions(merge: true));
        }

        final now = DateTime.now().toIso8601String();
        transaction.update(sourceChildRef.parent.parent!, {
          'lastUpdate': now,
        });
        transaction.update(linkedChildRef.parent.parent!, {
          'lastUpdate': now,
        });
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  // TODO:: sync sqflite database with firebase

  Future<bool> updateTransaction(String uid, String? otherParentId,
      ChildExpensesChangingModel trans) async {
    if (uid.isEmpty) {
      return false;
    }
    try {
      // await _root.doc(uid).collection('children').doc(trans.name)
      //     .collection('db').doc(trans.dateTime?.timeZoneName ?? '').set(trans.toMap());
      return true;
    } catch (e) {
      return false;
    }
  }
}

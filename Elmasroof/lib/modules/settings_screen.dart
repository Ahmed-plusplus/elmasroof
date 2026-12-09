import 'dart:convert';

import 'package:elmasroof/cubit/auth_cubit/auth_cubit.dart';
import 'package:elmasroof/cubit/home_cubit/home_cubit.dart';
import 'package:elmasroof/layouts/ads/interstitial_ad_screen.dart';
import 'package:elmasroof/layouts/alerts/failed_dialog.dart';
import 'package:elmasroof/layouts/alerts/merge_with_firebase_alert.dart';
import 'package:elmasroof/layouts/alerts/select_children_alert.dart';
import 'package:elmasroof/layouts/alerts/success_dialog.dart';
import 'package:elmasroof/layouts/alerts/unlink_children_alert.dart';
import 'package:elmasroof/models/child_model.dart';
import 'package:elmasroof/models/setting_sync_operation.dart';
import 'package:elmasroof/models/user_model.dart';
import 'package:elmasroof/modules/about_screen.dart';
import 'package:elmasroof/modules/forget_password_screen.dart';
import 'package:elmasroof/modules/qr_scanner_screen.dart';
import 'package:elmasroof/modules/rewards_screen.dart';
import 'package:elmasroof/shared/biometric_availability.dart';
import 'package:elmasroof/shared/components/components.dart';
import 'package:elmasroof/shared/constants/const_asset_images.dart';
import 'package:elmasroof/shared/app_device_info.dart';
import 'package:elmasroof/shared/enums/auth_type.dart';
import 'package:elmasroof/shared/enums/parent_type.dart';
import 'package:elmasroof/shared/network/local/hive/hive_storage.dart';
import 'package:elmasroof/shared/network/local/shared_preferences/shared_manager.dart';
import 'package:elmasroof/shared/network/remote/firebase/firebase_handler.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:svg_image_provider/svg_image_provider.dart';

class SettingsScreen extends StatefulWidget {
  SettingsScreen({super.key, required this.homeCubit});

  HomeCubit homeCubit;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Widget> items = [];
  late AuthCubit _authCubit;
  final ValueNotifier<bool> _isBiometricEnabled = ValueNotifier(
      SharedManager.getData(key: SharedManager.LOGIN_BIOMETRIC) ?? false);
  ValueNotifier<String> clientId =
      ValueNotifier(SharedManager.getData(key: SharedManager.USER_ID) ?? '');
  final FirebaseAuth _firebaseAuth = FirebaseAuth.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;
  InterstitialAdScreen interstitialAdScreen = InterstitialAdScreen();
  final HiveStorage _hiveStorage = HiveStorage();
  late ValueNotifier<(bool, bool)> linkNotifier;

  @override
  void initState() {
    super.initState();

    _authCubit = AuthCubit.get(context);
    bool isThereChildLinked =
        _hiveStorage.getAll()?.any((child) => child.otherParentId != null) ??
            false;
    bool isThereChildUnlinked =
        _hiveStorage.getAll()?.any((child) => child.otherParentId == null) ??
            false;
    linkNotifier = ValueNotifier((isThereChildLinked, isThereChildUnlinked));

    items = [
      // _changeRewardsValue(),
      _changePassword(),
      if (BiometricAvailability.instance.isSupported) _activateBiometerAuth(),
      _linkApp(),
      _aboutApp()
    ];
  }

  @override
  void dispose() {
    interstitialAdScreen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBarWidget(),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Expanded(
              flex: 2,
              child: ListView.separated(
                itemCount: items.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: items[index],
                ),
                separatorBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40.0),
                  child: Container(height: 1, color: Colors.grey,),
                ),
                physics: NeverScrollableScrollPhysics(),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder(
                  valueListenable: clientId,
                  builder: (context, value, child) {
                    if (value.isEmpty) return SizedBox();
                    return SizedBox(
                      width: 150,
                      height: 150,
                      child: PrettyQrView.data(
                          data: jsonEncode({
                            'type': 'link_parent_qr',
                            'app': 'Elmasroof',
                            'data': clientId.value,
                          }),
                          decoration: PrettyQrDecoration(
                            shape: const PrettyQrSmoothSymbol(
                              color: Colors.lightBlue,
                            ),
                            image: PrettyQrDecorationImage(
                              image: SvgImageProvider(
                                ConstAssetImages.expenses.path,
                              ),
                            ),
                            background: Colors.transparent,
                            quietZone: PrettyQrQuietZone.zero,
                          ),
                          errorCorrectLevel: QrErrorCorrectLevel.H),
                    );
                  }),
            ),
            Text('Version ${AppDeviceInfo.versionName}'),
            SizedBox(
              height: 8,
            ),
          ],
        ),
      ),
    );
  }

  Widget _changeRewardsValue() => GestureDetector(
        onTap: () => (((SharedManager.getData(key: SharedManager.PARENT_TYPE) ??
                        0) ==
                    0) ||
                (widget.homeCubit.hiveStorage
                        .getAll()
                        ?.every((child) => child.otherParentId == null) ??
                    true))
            ? Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (BuildContext context) => RewardsScreen(
                        callback: (context) => Navigator.of(context).pop())),
              )
            : showFailedDialog(
                context: context,
                message: 'حساب الأب هو المسؤول عن قيم الجوائز'),
        child: Row(
          children: [
            Icon(
              Icons.workspace_premium_outlined,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'تعديل قيم الجوائز',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  Widget _changePassword() => GestureDetector(
        onTap: () async {
          if (SharedManager.getData(key: SharedManager.LOGIN_BIOMETRIC) ??
              false) {
            if (await _authCubit.authenticateWithBiometrics()) {
              Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (BuildContext context) => ForgetPasswordScreen()),
              );
            }
          } else {
            Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (BuildContext context) => ForgetPasswordScreen()),
            );
          }
        },
        child: Row(
          children: [
            Icon(
              Icons.vpn_key,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'تغيير كلمة المرور',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  Widget _activateBiometerAuth() => Row(
        children: [
          Icon(
            Icons.fingerprint,
            color: Colors.grey,
          ),
          SizedBox(
            width: 8,
          ),
          Text(
            'تفعيل البصمة',
            style: TextStyle(fontSize: 26),
          ),
          Spacer(),
          ValueListenableBuilder(
              valueListenable: _isBiometricEnabled,
              builder: (context, value, child) {
                return Switch(
                    value: value,
                    activeTrackColor: Colors.lightBlue,
                    onChanged: (val) async {
                      print(val);
                      if (val) {
                        if (await _authCubit.authenticateWithBiometrics()) {
                          SharedManager.putData(
                              key: SharedManager.LOGIN_BIOMETRIC, value: true);
                          _isBiometricEnabled.value = true;
                        }
                      } else {
                        SharedManager.putData(
                            key: SharedManager.LOGIN_BIOMETRIC, value: false);
                        _isBiometricEnabled.value = false;
                      }
                    });
              }),
          Spacer(),
          Spacer(),
          Spacer(),
          Spacer(),
        ],
      );

  Widget _aboutApp() => GestureDetector(
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (context) => AboutScreen())),
        child: Row(
          children: [
            Icon(
              Icons.info,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'عن التطبيق',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  Widget _linkAppWithGmail() => GestureDetector(
        onTap: () => loginWithGoogle(),
        child: Row(
          children: [
            Icon(
              Icons.link,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'ربط التطبيق بحساب جوجل',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  void loginWithGoogle() async {
    UserCredential? userCredential = await signInWithGoogle();
    if (userCredential != null) {
      if (userCredential.additionalUserInfo?.isNewUser ?? false) {
        // First time sign-in
        showSuccessDialog(context: context, message: 'تم التسجيل بنجاح');
        await _setClientIdValue(userCredential.user?.uid ?? '');
        // Sync local storage with Firebase
        await FirebaseHandler.instance.addNewUser(
          UserModel(
            uid: userCredential.user?.uid ?? '',
            parentType:
                SharedManager.getData(key: SharedManager.PARENT_TYPE) ?? 0,
            lastUpdate: DateTime.now(),
            children: _hiveStorage.getAll() ?? [],
          ),
        );
        FirebaseHandler.instance.listenToChildChanges(widget.homeCubit,
            SharedManager.getData(key: SharedManager.USER_ID) ?? '');
      } else {
        await _setClientIdValue(userCredential.user?.uid ?? '');
        // Subsequent sign-in
        showMergeWithFirebaseAlert(
          context: context,
          onPreviousChoose: () {
            /*get all data from firebase then clear and write it to local storage*/
            widget.homeCubit
                .getAllDataFromFirebase(userCredential.user?.uid ?? '', 
                () => linkNotifier.value = (
                            _hiveStorage.getAll()?.any(
                                    (child) => child.otherParentId != null) ??
                                false,
                            _hiveStorage.getAll()?.any(
                                    (child) => child.otherParentId == null) ??
                                false
                          ));
          },
          onCurrentChoose: () {
            /*clear firebase data then sync local storage with firebase*/
            FirebaseHandler.instance
                .removeAllData(userCredential.user?.uid ?? '')
                .then((value) {
              FirebaseHandler.instance
                  .addNewUser(
                UserModel(
                  uid: userCredential.user?.uid ?? '',
                  parentType:
                      SharedManager.getData(key: SharedManager.PARENT_TYPE) ??
                          0,
                  lastUpdate: DateTime.now(),
                  children: _hiveStorage.getAll() ?? [],
                ),
              )
                  .then((value) {
                print('Data synced with Firebase');
                FirebaseHandler.instance.listenToChildChanges(widget.homeCubit,
                    SharedManager.getData(key: SharedManager.USER_ID) ?? '');
              }).catchError(
                      (e) => print('Error syncing data with Firebase: $e'));
            }).catchError(
                    (e) => print('Error removing data from Firebase: $e'));
          },
          adScreen: interstitialAdScreen,
        );
      }
    } else {
      showFailedDialog(context: context, message: 'لم يتم تسجيل الدخول');
    }
  }

  Future<UserCredential?> signInWithGoogle() async {
    try {
      // Initialize Google Sign-In
      await _googleSignIn.initialize();

      // Show Google account selection
      final GoogleSignInAccount googleUser = await _googleSignIn.authenticate();

      // Get authentication information
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      debugPrint('ID Token exists: ${googleAuth.idToken != null}');

      // Create Firebase credential
      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      // Sign in to Firebase
      return await _firebaseAuth.signInWithCredential(credential);
    } on GoogleSignInException catch (e) {
      print('Google Sign-In error: $e');
      return null;
    } catch (e) {
      print('Firebase authentication error: $e');
      return null;
    }
  }

  Widget _linkApp() => ValueListenableBuilder(
        valueListenable: clientId,
        builder: (context, value, child) {
          return value.isEmpty
              ? _linkAppWithGmail()
              : ValueListenableBuilder(
                  valueListenable: linkNotifier,
                  builder: (context, value, child) {
                    return (value.$1 && value.$2)
                        ? ListView.separated(
                            itemBuilder: (context, index) {
                              if (index == 0) return _linkAppWithOtherParent();
                              if (index == 1) {
                                return _unlinkAppWithOtherParent();
                              }
                              return _scanChildSettingSync();
                            },
                            separatorBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 32.0, vertical: 8.0),
                              child: Container(
                                height: 1,
                                color: Colors.grey,
                              ),
                            ),
                            itemCount: 3,
                            shrinkWrap: true,
                          )
                        : (value.$1)
                            ? ListView.separated(
                                itemBuilder: (context, index) => index == 0
                                    ? _unlinkAppWithOtherParent()
                                    : _scanChildSettingSync(),
                                separatorBuilder: (context, index) => Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 32.0, vertical: 8.0),
                                  child: Container(
                                    height: 1,
                                    color: Colors.grey,
                                  ),
                                ),
                                itemCount: 2,
                                shrinkWrap: true,
                              )
                            : _linkAppWithOtherParent();
                  });
        },
      );

  Widget _linkAppWithOtherParent() => GestureDetector(
        onTap: () => handleLinkParents(),
        child: Row(
          children: [
            Icon(
              Icons.link,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'ربط الأطفال بحساب ${SharedManager.getData(key: SharedManager.PARENT_TYPE) == 1 ? "الأب" : "الأم"}',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  Widget _scanChildSettingSync() => GestureDetector(
        onTap: () => handleChildSettingSync(),
        child: Row(
          children: [
            Icon(Icons.sync, color: Colors.grey),
            SizedBox(width: 8),
            Text('تأكيد عملية', style: TextStyle(fontSize: 28)),
          ],
        ),
      );

  Widget _unlinkAppWithOtherParent() => GestureDetector(
        onTap: () => handleUnlinkParents(),
        child: Row(
          children: [
            Icon(
              Icons.link_off,
              color: Colors.grey,
            ),
            SizedBox(
              width: 8,
            ),
            Text(
              'فك الإرتباط بحساب ${SharedManager.getData(key: SharedManager.PARENT_TYPE) == 1 ? "الأب" : "الأم"}',
              style: TextStyle(fontSize: 28),
            ),
          ],
        ),
      );

  Future<void> _setClientIdValue(String uid) async {
    clientId.value = uid;
    await SharedManager.putData(key: SharedManager.USER_ID, value: uid);
    print('clientId: $uid');
  }

  Future<void> handleLinkParents() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const QRScannerScreen(mode: QRScannerMode.linkParent),
      ),
    );
    if (result != null) {
      print('Scanned data: $result');
      if (result == 'Invalid QR for app') {
        showFailedDialog(
            context: context, message: 'هذا الرمز غير صالح مع التطبيق');
      } else if (result == 'Invalid QR format') {
        showFailedDialog(context: context, message: 'الرمز غير صالح');
      } else if (result == 'No QR detected') {
        showFailedDialog(context: context, message: 'لم يتم مسح أي رمز');
      } else {
        if (result == clientId.value) {
          showFailedDialog(
              context: context, message: 'لا يمكن ربط الحساب بنفسه');
        } else {
          // Link the children to the other parent's account
          FirebaseHandler.instance.getUser(result).then((otherParent) {
            if (otherParent != null) {
              int currentParent =
                  SharedManager.getData(key: SharedManager.PARENT_TYPE) ?? 0;
              if (otherParent.parentType == currentParent) {
                showFailedDialog(
                    context: context,
                    message: 'لا يمكن ربط الأطفال بحساب من نفس النوع (أب/أم)');
                return;
              }
              if (currentParent == 1) {
                Set<String>? pairedChild = _hiveStorage
                    .getAll()
                    ?.where((child) => child.otherParentId != null)
                    .map((child) => child.otherParentId!)
                    .toSet();
                if (pairedChild?.firstOrNull != otherParent.uid) {
                  showFailedDialog(
                      context: context,
                      message: 'غير مسموح للأم بالارتباط بأكثر من أب');
                  return;
                }
              }
              // create alert to confirm linking the children to the other parent's account
              showSelectChildrenAlert(
                  context: context,
                  yourChildren: _hiveStorage
                          .getAll()
                          ?.where((child) => child.otherParentId == null)
                          .toList() ??
                      [],
                  otherChildren: otherParent.children
                      .where((child) =>
                          child.otherParentId == null &&
                          (_hiveStorage
                                  .getAll()
                                  ?.where(
                                      (child) => child.otherParentId != null)
                                  .every((localChild) =>
                                      localChild.name != child.name) ??
                              true))
                      .toList(),
                  otherParentId: result,
                  adScreen: InterstitialAdScreen(),
                  onDismiss: () => showSuccessDialog(
                      context: context,
                      message:
                          'تم ربط الأطفال بحساب ${SharedManager.getData(key: SharedManager.PARENT_TYPE) == 1 ? "الأب" : "الأم"}',
                      onDismiss: () => linkNotifier.value = (
                            _hiveStorage.getAll()?.any(
                                    (child) => child.otherParentId != null) ??
                                false,
                            _hiveStorage.getAll()?.any(
                                    (child) => child.otherParentId == null) ??
                                false
                          )));
            } else {
              showFailedDialog(
                  context: context,
                  message: 'لم يتم العثور على بيانات الحساب الآخر');
            }
          }).catchError((e) => print('Error fetching data from Firebase: $e'));
        }
      }
    }
  }

  Future<void> handleChildSettingSync() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const QRScannerScreen(mode: QRScannerMode.childSettingSync),
      ),
    );

    if (!mounted || result == null) return;

    if (result == 'Invalid QR for app' ||
        result == 'Invalid QR format' ||
        result == 'No QR detected' ||
        result == 'Invalid QR for current action') {
      showFailedDialog(
          context: context, message: 'الرمز غير مخصص لمزامنة تغييرات الطفل');
      return;
    }

    try {
      final scannedData = jsonDecode(result);
      final operation = SettingSyncOperation.fromJson(
        Map<String, dynamic>.from(scannedData['data'] as Map),
      );
      final currentUid =
          SharedManager.getData(key: SharedManager.USER_ID) as String? ?? '';

      if (currentUid != operation.linkedUid) {
        showFailedDialog(
            context: context, message: 'هذا الرمز مخصص للحساب المرتبط الآخر');
        return;
      }

      final applied =
          await FirebaseHandler.instance.applyChildSettingOperation(operation);
      if (!applied) {
        showFailedDialog(
            context: context, message: 'تعذر تطبيق التغيير على السحابة');
        return;
      }

      final sourceUser =
          await FirebaseHandler.instance.getUser(operation.sourceUid);
      if (sourceUser != null) {
        final child = sourceUser.children
            .where((item) => item.name == operation.childName)
            .firstOrNull;
        if (child != null) {
          await _hiveStorage.put(child.name, child);
        }
      }

      showSuccessDialog(
        context: context,
        message: 'تم التغيير بنجاح',
        onDismiss: () {},
      );
    } catch (_) {
      showFailedDialog(
          context: context, message: 'الرمز غير صالح لمزامنة تغييرات الطفل');
    }
  }

  void handleUnlinkParents() {
    // Unlink all children from the other parent's account
    showUnlinkChildrenAlert(
        context: context,
        children: _hiveStorage
                .getAll()
                ?.where((child) => child.otherParentId != null)
                .toList() ??
            [],
        adScreen: interstitialAdScreen,
        onDismiss: () => showSuccessDialog(
            context: context,
            message:
                'تم فك ربط الأطفال من حساب ${SharedManager.getData(key: SharedManager.PARENT_TYPE) == 1 ? "الأب" : "الأم"}',
            onDismiss: () => linkNotifier.value = (
                  _hiveStorage
                          .getAll()
                          ?.any((child) => child.otherParentId != null) ??
                      false,
                  _hiveStorage
                          .getAll()
                          ?.any((child) => child.otherParentId == null) ??
                      false
                )));
  }
}

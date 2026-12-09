import 'dart:ui';

import 'package:elmasroof/models/setting_sync_operation.dart';
import 'package:elmasroof/shared/components/components.dart';
import 'package:elmasroof/shared/constants/const_asset_images.dart';
import 'package:elmasroof/shared/network/local/shared_preferences/shared_manager.dart';
import 'package:flutter/material.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:svg_image_provider/svg_image_provider.dart';

Future<void> showSettingSyncAlert({
  required BuildContext context,
  required SettingSyncOperation operation,
}) async {
  await showGeneralDialog(
    context: context,
    pageBuilder: (context, animation, secondaryAnimation) {
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        alignment: Alignment.center,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 1, sigmaY: 1),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'على ${SharedManager.getData(key: SharedManager.PARENT_TYPE) == 1 ? "الأب" : "الأم"} تأكيد العملية فى الإعدادات من خلال مسح الqr code',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 220,
                  height: 220,
                  child: PrettyQrView.data(
                    data: operation.toQrPayload(),
                    decoration: PrettyQrDecoration(
                      shape:
                          const PrettyQrSmoothSymbol(color: Colors.lightBlue),
                      image: PrettyQrDecorationImage(
                        image: SvgImageProvider(ConstAssetImages.expenses.path),
                      ),
                      background: Colors.transparent,
                      quietZone: PrettyQrQuietZone.zero,
                    ),
                    errorCorrectLevel: QrErrorCorrectLevel.H,
                  ),
                ),
                const SizedBox(height: 16),
                createButton(
                  text: 'تم',
                  icon: Icons.check,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    },
    barrierLabel: 'setting sync qr',
    barrierDismissible: true,
  );
}

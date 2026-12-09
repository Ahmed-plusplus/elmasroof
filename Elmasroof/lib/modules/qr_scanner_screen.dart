import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

enum QRScannerMode {
  linkParent,
  childSettingSync,
}

class QRScannerScreen extends StatelessWidget {
  const QRScannerScreen({
    super.key,
    required this.mode,
  });

  final QRScannerMode mode;

  @override
  Widget build(BuildContext context) {
    var isDetected = false;

    return Scaffold(
      body: MobileScanner(
        onDetect: (BarcodeCapture capture) {
          if (isDetected) return;
          isDetected = true;

          final barcode = capture.barcodes.first;

          final String? rawValue = barcode.rawValue;

          if (rawValue == null) {
            Navigator.pop(context, 'No QR detected');
            return;
          }

          try {
            final data = jsonDecode(rawValue);

            if (data['app'] != 'Elmasroof') {
              Navigator.pop(context, 'Invalid QR for app');
              return;
            }

            if (mode == QRScannerMode.linkParent &&
                data['type'] == 'link_parent_qr') {
              Navigator.pop(context, data['data'].toString());
              return;
            }

            if (mode == QRScannerMode.childSettingSync &&
                data['type'] == 'child_setting_sync') {
              Navigator.pop(context, jsonEncode(data));
              return;
            }

            Navigator.pop(context, 'Invalid QR for current action');
          } catch (_) {
            Navigator.pop(context, 'Invalid QR format');
          }
        },
      ),
    );
  }
}

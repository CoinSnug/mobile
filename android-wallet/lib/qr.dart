import 'package:coinsnug_btc/wallet_material.dart';

import 'bitcoin_address.dart';
import 'assets.dart';
import 'wallet.dart' show nativeDestination;

/// Fixed-size byte-mode QR version 3-L for a validated ASCII mainnet address.
/// One block of 55 data and 15 parity bytes. The white border is included.
final class AddressQR {
  static const size = 37;
  final _grid = List.generate(29, (_) => List<int>.filled(29, -1));
  bool dark(int x, int y) =>
      x >= 4 && y >= 4 && x < 33 && y < 33 && _grid[y - 4][x - 4] == 1;

  AddressQR(String text, {Asset asset = Asset.btc}) {
    if (text.isEmpty ||
        text.length > 53 ||
        text.codeUnits.any((v) => v > 127)) {
      throw const FormatException();
    }
    if (asset == Asset.btc) {
      if (!text.startsWith('bc1q') ||
          BitcoinAddress.parse(text)?.text != text ||
          text.length != 42)
        throw const FormatException();
    } else if (nativeDestination(asset, text) != text) {
      throw const FormatException();
    }
    final bytes = [
      0x40 | (text.length >> 4),
      ((text.length & 15) << 4) | (text.codeUnitAt(0) >> 4),
    ];
    for (var i = 1; i < text.length; i++) {
      bytes.add((text.codeUnitAt(i - 1) & 15) << 4 | text.codeUnitAt(i) >> 4);
    }
    bytes.add((text.codeUnitAt(text.length - 1) & 15) << 4);
    for (var i = 0; bytes.length < 55; i++) {
      bytes.add(i.isEven ? 0xec : 0x11);
    }
    bytes.addAll(_parity(bytes));

    void mark(int x, int y, bool black) => _grid[y][x] = black ? 1 : 0;
    for (var i = 0; i < 29; i++) {
      mark(i, 6, i.isEven);
      mark(6, i, i.isEven);
    }
    for (final (cx, cy, r) in [
      (3, 3, 4),
      (25, 3, 4),
      (3, 25, 4),
      (22, 22, 2),
    ]) {
      for (int x = -r; x <= r; x++) {
        for (int y = -r; y <= r; y++) {
          if (cx + x < 0 || cy + y < 0 || cx + x >= 29 || cy + y >= 29)
            continue;
          final d = x.abs() > y.abs() ? x.abs() : y.abs();
          mark(cx + x, cy + y, r == 4 ? d != 4 && d != 2 : d != 1);
        }
      }
    }
    // L correction, mask 0. Mirror the precomputed format bits.
    for (int i = 0; i < 15; i++) {
      final bit = (0x77c4 >> i) & 1 == 1;
      if (i < 8) {
        mark(8, i < 6 ? i : i + 1, bit);
        mark(28 - i, 8, bit);
      } else {
        mark(i == 8 ? 7 : 14 - i, 8, bit);
        mark(8, 14 + i, bit);
      }
    }
    mark(8, 21, true);
    int offset = 0;
    bool up = true;
    for (int right = 28; right > 0; right -= 2) {
      if (right == 6) right--;
      for (int j = 0; j < 29; j++) {
        final y = up ? 28 - j : j;
        for (int x = right; x >= right - 1; x--) {
          if (_grid[y][x] != -1) continue;
          final bit =
              offset < 560 && (bytes[offset ~/ 8] >> (7 - offset % 8)) & 1 == 1;
          mark(x, y, bit != (x + y).isEven);
          offset++;
        }
      }
      up = !up;
    }
    if (offset != 567) throw const FormatException();
  }

  static List<int> _parity(List<int> data) {
    int multiply(int a, int b) {
      int product = 0;
      while (b != 0) {
        if (b.isOdd) product ^= a;
        a = (a << 1) ^ (a >= 128 ? 0x11d : 0);
        b >>= 1;
      }
      return product;
    }

    var generator = [1];
    var root = 1;
    for (int i = 0; i < 15; i++) {
      generator.add(0);
      for (int j = generator.length - 1; j > 0; j--) {
        generator[j] ^= multiply(generator[j - 1], root);
      }
      root = multiply(root, 2);
    }
    final result = [...data, ...List.filled(15, 0)];
    for (int i = 0; i < data.length; i++) {
      final factor = result[i];
      for (int j = 0; j < 16; j++) {
        result[i + j] ^= multiply(generator[j], factor);
      }
    }
    return result.sublist(data.length);
  }
}

class AddressPainter extends CustomPainter {
  final String text;
  final AddressQR grid;
  AddressPainter(this.text, {Asset asset = Asset.btc})
    : grid = AddressQR(text, asset: asset);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..isAntiAlias = false
      ..color = Colors.white;
    canvas.drawRect(Offset.zero & size, p);
    p.color = const Color(0xff101932);
    final u = size.width / AddressQR.size;
    for (int y = 0; y < AddressQR.size; y++) {
      for (int x = 0; x < AddressQR.size; x++) {
        if (grid.dark(x, y))
          canvas.drawRect(Rect.fromLTWH(x * u, y * u, u, u), p);
      }
    }
  }

  @override
  bool shouldRepaint(AddressPainter oldDelegate) => text != oldDelegate.text;
}

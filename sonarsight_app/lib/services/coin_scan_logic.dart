import 'currency_inference_service.dart';

/// Best-effort coin labeling for a scan.
///
/// The coin model is less reliable than the bill model. These rules still
/// keep a coin result in the scan so ₱1, ₱5, ₱10, and ₱20 coins are named
/// instead of being dropped from the wallet flow.
class CoinScanLogic {
  CoinScanLogic._();

  static const Set<int> supported = {1, 5, 10, 20};

  /// Coins that are never a banknote. ₱20 can be either, so it needs [source].
  static const Set<int> alwaysCoin = {1, 5, 10};

  static bool isSupported(int denomination) => supported.contains(denomination);

  /// Parallel to [denominations]. True when that piece should be spoken as a coin.
  static List<bool> flagsFor({
    required List<int> denominations,
    required List<CurrencyDetectionBox> boxes,
  }) {
    if (boxes.length == denominations.length && boxes.isNotEmpty) {
      return [
        for (var i = 0; i < denominations.length; i++)
          _isCoinPiece(denominations[i], boxes[i].source),
      ];
    }
    return [
      for (final amount in denominations) alwaysCoin.contains(amount),
    ];
  }

  static bool _isCoinPiece(int denomination, CurrencyDetectionSource source) {
    if (!isSupported(denomination)) return false;
    if (alwaysCoin.contains(denomination)) return true;
    return source == CurrencyDetectionSource.coin;
  }
}

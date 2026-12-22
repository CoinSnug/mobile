import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:flutter_test/flutter_test.dart';

const _legacy = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa';
const _nested = '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy';
const _zeroHash = '1111111111111111111114oLvT2';
// BIP 173 and BIP 350 published witness examples.
// https://bips.dev/173/ and https://bips.dev/350/
const _wpkh = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
const _wsh = 'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3';
const _tr = 'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0';

void main() {
  const vectors = <String, String>{
    _legacy: '76a91462e907b15cbf27d5425399ebf6f0fb50ebb88f1888ac',
    _nested: 'a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb87',
    _zeroHash: '76a914000000000000000000000000000000000000000088ac',
    _wpkh: '0014751e76e8199196d454941c45d1b3a323f1433bd6',
    _wsh:
        '00201863143c14c5166804bd19203356da136c985678cd4d27a1b8c6329604903262',
    _tr: '512079be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798',
  };

  test('Public mainnet examples map to exact scriptPubKeys', () {
    for (final entry in vectors.entries) {
      final address = BitcoinAddress.parse('  ${entry.key} ');
      expect(address?.text, entry.key);
      expect(address?.scriptHex, entry.value);
    }
  });

  test('Case normalization is limited to unmixed Bech32 and Bech32m', () {
    for (final example in [_wpkh, _wsh, _tr]) {
      final lower = BitcoinAddress.parse(example)!;
      final upper = BitcoinAddress.parse(example.toUpperCase())!;
      expect(upper.text, example);
      expect(upper.scriptHex, lower.scriptHex);
      expect({upper, lower}.length, 1);
      expect(BitcoinAddress.parse(example.replaceFirst('b', 'B')), isNull);
    }
    expect(BitcoinAddress.parse(_legacy.toLowerCase()), isNull);
    expect(BitcoinAddress.parse(_nested.toUpperCase()), isNull);
  });

  test('Single-symbol mutations and noncanonical leading zeros fail', () {
    for (final text in vectors.keys) {
      for (var i = 0; i < text.length; i++) {
        final other = text[i] == 'q' ? 'p' : 'q';
        expect(
          BitcoinAddress.parse(text.replaceRange(i, i + 1, other)),
          isNull,
        );
      }
    }
    for (final text in [
      '1$_legacy',
      '1$_nested',
      '1$_zeroHash',
      _zeroHash.substring(1),
      _legacy.replaceFirst('A', '0'),
      _nested.replaceFirst('J', 'I'),
      '3${'z' * 34}',
      '1${'z' * 34}',
    ]) {
      expect(BitcoinAddress.parse(text), isNull);
    }
  });

  test('Test networks and foreign formats cannot become mainnet requests', () {
    for (final text in [
      'mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn',
      '2N2JD6wb56AfK4tfmM6PwdVmoYk2dCKf4Br',
      'tb1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3q0sl5k7',
      'tb1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vq47Zagq',
      'bcrt1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqc8gma6',
      '0x${'a' * 40}',
      'a' * 64,
      'K${'a' * 51}',
      'xpub${'b' * 107}',
    ]) {
      expect(BitcoinAddress.parse(text), isNull);
    }
  });

  test('BIP 350 wrong encodings, lengths, checksum and padding fail', () {
    for (final text in [
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqh2y7hd',
      'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kemeawh',
      'bc1p38j9r5y49hruaue7wxjce0updqjuyyx0kh56v8s25huc6995vvpql3jow4',
      'BC130XLXVLHEMJA6C4DQV22UAPCTQUPFHLXM9H8Z3K2E72Q4K9HCZ7VQ7ZWS8R',
      'bc1pw5dgrnzv',
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7v8n0nx0muaewav253zgeav',
      'BC1QR508D6QEJXTDG4Y5R3ZARVARYV98GJ9P',
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7v07qwwzcrf',
      'bc1gmk9yu',
      // Valid Bech32m checksum, nonzero padding in the last data symbol.
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vplqq80a',
    ]) {
      expect(BitcoinAddress.parse(text), isNull);
    }
  });

  test('Unsupported witness versions and non-Taproot v1 fail closed', () {
    for (final text in [
      'BC1SW50QGDZ25J',
      'bc1zw508d6qejxtdg4y5r3zarvaryvaxxpcs',
      'bc1z0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vq2tdauy',
      'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxmcc2tqp',
      'bc1pw508d6qejxtdg4y5r3zarvary0c5xw7kw508d6qejxtdg4y5r3zarvary0c5xw7kt5nd6y',
    ]) {
      expect(BitcoinAddress.parse(text), isNull);
    }
  });

  test(
    'Reject URIs, multiple addresses, controls, lookalikes and oversized data',
    () {
      for (final text in [
        '',
        ' ',
        '1',
        '3',
        'bc1',
        'bitcoin:$_legacy?amount=1',
        'bitcoin:$_wpkh',
        '$_tr#A',
        '$_legacy?x=1',
        '$_tr/../txs',
        '$_legacy $_nested',
        '$_tr\n$_wpkh',
        '$_legacy\x00',
        '\t$_wpkh',
        '$_tr\n',
        '\ufeff$_tr',
        '\u00a0$_tr',
        _wpkh.replaceFirst('c', '\u0441'),
        _nested.replaceFirst('J', ' J'),
        _tr.replaceFirst('p', '\u200bp'),
        '${' ' * 10000}$_legacy',
      ]) {
        expect(BitcoinAddress.parse(text), isNull);
      }
    },
  );
}

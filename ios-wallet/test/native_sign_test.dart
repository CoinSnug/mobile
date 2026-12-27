import 'dart:convert';
import 'dart:typed_data';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter_test/flutter_test.dart';

// Public, disposable entropy shared with the Bitcoin BIP84 fixtures. No RPCs.
// Addresses and signed bytes independently generated with Python/OpenSSL,
// eth-account 0.14.0, solders 0.29.0 and xrpl-py 5.2.2.
Uint8List _fixture({bool reverse = false}) =>
    Uint8List.fromList(List.generate(32, (i) => reverse ? 31 - i : i));

const _evm = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const _evmTo = '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d';
const _sol = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
const _solTo = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
const _xrp = 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu';
const _xrpTo = 'rEKpuPLqAFQpspBqvhRTEDaiBii27c2hpJ';

NativePlan _evmPlan(
  Asset asset, {
  NativeFee level = NativeFee.standard,
  int price = 2000000000,
  BigInt? fee,
  String to = _evmTo,
  int? tag,
  int? limit,
  int nonce = 0,
  BigInt? amount,
}) => NativePlan(
  asset: asset,
  level: level,
  from: _evm,
  to: to,
  nonce: nonce,
  amount: amount ?? BigInt.parse('1000000000000000123'),
  gasPrice: BigInt.from(price),
  gasLimit: limit,
  fee: fee ?? BigInt.from((limit ?? 21000) * price),
  tag: tag,
);

NativePlan _solPlan({
  String blockhash = '1thX6LZfHDZZKUs92febYZhYRcXddmzfzF2NvTkPNE',
  NativeFee level = NativeFee.standard,
  int fee = 5000,
}) => NativePlan(
  asset: Asset.sol,
  level: level,
  from: _sol,
  to: _solTo,
  amount: BigInt.from(1250001),
  blockhash: blockhash,
  lastValidHeight: 333,
  fee: BigInt.from(fee),
);

NativePlan _xrpPlan(
  int? tag, {
  NativeFee level = NativeFee.standard,
  int base = 12,
}) => NativePlan(
  asset: Asset.xrp,
  level: level,
  from: _xrp,
  to: _xrpTo,
  nonce: 90000000,
  amount: BigInt.from(1250001),
  lastLedger: 100000020,
  tag: tag,
  fee: level.adjust(BigInt.from(base)),
);

void main() {
  test(
    'Authenticated entropy restores the same accounts and preserves Bitcoin',
    () async {
      final raw = _fixture();
      final addresses = await nativeAddresses(raw);
      expect(raw, everyElement(0));
      expect(addresses, {
        Asset.eth: _evm,
        Asset.usdt: _evm,
        Asset.bnb: _evm,
        Asset.xrp: _xrp,
        Asset.sol: _sol,
      });
      expect(await nativeAddresses(_fixture(reverse: true)), {
        Asset.eth: _evmTo,
        Asset.usdt: _evmTo,
        Asset.bnb: _evmTo,
        Asset.xrp: _xrpTo,
        Asset.sol: _solTo,
      });
      expect(
        await rebuildFromEntropy(_fixture()),
        'bc1qslk39wvggqa0vl8nd6jckaz54dw3vk45c5w60m',
      );
      final malformed = Uint8List.fromList([1, 2, 3]);
      await expectLater(nativeAddresses(malformed), throwsFormatException);
      expect(malformed, everyElement(0));
    },
  );

  test(
    'EIP-55 checks mixed case, accepts lower case, blocks reserved and foreign addresses',
    () {
      const example = '0x5AEDA56215b167893e80B4fE645BA6d5Bab767DE';
      for (final asset in [Asset.eth, Asset.bnb, Asset.usdt]) {
        expect(nativeDestination(asset, example.toLowerCase()), example);
        for (final bad in [
          example.replaceFirst('A', 'a'),
          '0x${'0' * 40}',
          '0x${'0' * 36}ffff',
          'ethereum:$_evm@1',
          '$_evm\n',
          _xrp,
          _sol,
        ]) {
          expect(() => nativeDestination(asset, bad), throwsFormatException);
        }
      }
    },
  );

  test('USDT is fixed to the Ethereum mainnet contract and six decimals', () {
    expect(Asset.usdt.chainId, 1);
    expect(Asset.usdt.feeAsset, Asset.eth);
    expect(usdtContract, '0xdAC17F958D2ee523a2206206994597C13D831ec7');
    final units = Asset.usdt.parseAmount('1.250001');
    expect(units, BigInt.from(1250001));
    expect(() => Asset.usdt.parseAmount('0.0000001'), throwsFormatException);
    // eth-abi encoder + eth-utils function_signature_to_4byte_selector.
    expect(
      usdtCall(_evmTo, units),
      '0xa9059cbb'
      '0000000000000000000000007a7a3c3ccfade71330ebbde3a114879cf193d86d'
      '00000000000000000000000000000000000000000000000000000000001312d1',
    );
    for (final bad in [usdtContract, usdtContract.toLowerCase()]) {
      expect(() => nativeDestination(Asset.usdt, bad), throwsFormatException);
      expect(() => usdtCall(bad, units), throwsFormatException);
    }
  });

  test(
    'USDT requires a reviewed gas limit and a matching capped ETH fee',
    () async {
      expect(maxNativeFee(Asset.usdt), BigInt.from(45000000000000000));
      for (final plan in [
        _evmPlan(Asset.usdt),
        _evmPlan(Asset.usdt, limit: 20999),
        _evmPlan(Asset.usdt, limit: 150001),
        _evmPlan(Asset.usdt, limit: 85000, price: 300000000001),
        _evmPlan(Asset.usdt, limit: 85000, fee: BigInt.one),
        _evmPlan(Asset.eth, limit: 21000),
        _evmPlan(Asset.bnb, limit: 21000),
      ]) {
        await expectLater(signNative(_fixture(), plan), throwsFormatException);
      }
    },
  );

  test(
    'USDT rejects unsafe destinations, other accounts and invalid integer amounts',
    () async {
      for (final plan in [
        _evmPlan(Asset.usdt, limit: 85000, to: usdtContract),
        _evmPlan(Asset.usdt, limit: 85000, to: _evm),
        _evmPlan(Asset.usdt, limit: 85000, to: _sol),
        _evmPlan(Asset.usdt, limit: 85000, amount: BigInt.zero),
        _evmPlan(Asset.usdt, limit: 85000, amount: BigInt.one << 256),
      ]) {
        await expectLater(signNative(_fixture(), plan), throwsFormatException);
      }
      await expectLater(
        signNative(_fixture(reverse: true), _evmPlan(Asset.usdt, limit: 85000)),
        throwsFormatException,
      );
    },
  );

  test('XRP checksum and Solana account type are checked before signing', () {
    for (final bad in [
      _xrp.replaceFirst('3', '5'),
      'r$_xrp',
      '$_xrp?dt=42',
      'rrrrrrrrrrrrrrrrrrrrrhoLvTp',
      'rrrrrrrrrrrrrrrrrrrrBZbvji',
      _sol,
    ]) {
      expect(() => nativeDestination(Asset.xrp, bad), throwsFormatException);
    }
    for (final bad in [
      '1' * 32,
      '1$_sol',
      _xrp,
      'solana:$_sol',
      '8qbHbw2BbbTHBW1sbeqakYXVKRQM8Ne7pLK7m6CVfeR',
    ]) {
      expect(() => nativeDestination(Asset.sol, bad), throwsFormatException);
    }
  });

  test('Exact Solana fee message matches solders and signs the same bytes', () {
    expect(
      base64Encode(solanaMessage(_solPlan(fee: 0))),
      'AQABA0FGOBhHl5PHVwX2mEp93SL4PT6WjFwsA2zsiBrd/Vzs1gOI3E8H5lTsaiR5oC0D'
      'Bpv/yVWen53EyvWNGOhkwaYAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB'
      'AgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fAQICAAEMAgAAANESEwAAAAAA',
    );
    expect(
      () => solanaMessage(_solPlan(blockhash: '1' * 32)),
      throwsFormatException,
    );
  });

  test(
    'SOL priority instructions match the requested lamports with no rounding',
    () {
      expect(maxNativeFee(Asset.sol), BigInt.from(7500));
      for (final (level, tip) in [
        (NativeFee.boosted, 1250),
        (NativeFee.priority, 2500),
      ]) {
        final message = solanaMessage(_solPlan(level: level, fee: 0));
        expect(message, solanaMessage(_solPlan(level: level, fee: 5000 + tip)));
        // Legacy header, 4 account keys and a recent blockhash precede the 3 instructions.
        final instructions = ByteData.sublistView(message, 4 + 4 * 32 + 32);
        expect(instructions.getUint8(0), 3);
        final limit = instructions.getUint32(5, Endian.little);
        final price = instructions.getUint64(13, Endian.little);
        expect(limit, 5000);
        expect(limit * price, tip * 1000000);
      }
    },
  );

  test(
    'SOL refuses a level/fee mismatch or an unsigned fee query at signing',
    () async {
      for (final plan in [
        _solPlan(fee: 6250),
        _solPlan(level: NativeFee.boosted, fee: 5000),
        _solPlan(level: NativeFee.boosted, fee: 7500),
        _solPlan(level: NativeFee.priority, fee: 6250),
        _solPlan(level: NativeFee.priority, fee: 7501),
        _solPlan(level: NativeFee.priority, fee: 0),
      ]) {
        await expectLater(signNative(_fixture(), plan), throwsFormatException);
      }
    },
  );

  final vectors = <(String, NativePlan, String, String)>[
    (
      'SOL boosted at 6250 lamports',
      _solPlan(level: NativeFee.boosted, fee: 6250),
      '4xFnXydcuwYN1iArLwNDKRB4BV1LLRgZ8h5Gsz2HqSkPWFKXtR6bfGzjVM81h7ZMGDptG8G5tqRoscwpMdfz784a',
      'AcWzY3aIiDvZnmlyLnUN898SzZY1N0FlKuKW2C+QNuO1XH84kIm7UcIQHilEt4oLnBkc'
          'L+eLZJLZaSoo/ntdUgsBAAIEQUY4GEeXk8dXBfaYSn3dIvg9PpaMXCwDbOyIGt39XOzW'
          'A4jcTwfmVOxqJHmgLQMGm//JVZ6fncTK9Y0Y6GTBpgAAAAAAAAAAAAAAAAAAAAAAAAAA'
          'AAAAAAAAAAAAAAAAAwZGb+UhFzL/7K26csOb57yM5bvF9xJrLEObOkAAAAAAAQIDBAUG'
          'BwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHwMDAAUCiBMAAAMACQOQ0AMAAAAAAAICAAEM'
          'AgAAANESEwAAAAAA',
    ),
    (
      'SOL priority at 7500 lamports',
      _solPlan(level: NativeFee.priority, fee: 7500),
      'W3EBRA884oSCLdqh4oVW5ge7RZCrboeB4GqPEZZLrkKmUopAZomptQuHgJ4vDgU8fBvNQrQ89NEgQ46B4VojDCd',
      'ARkKpz3fLjt1n55gccb0zOvSN4cNUr9gQ2WZfBspAObCZZD6Cq7ftPB6R+VuEjJ0hObZ'
          '1I3v1EmfRpzTdiK7lAIBAAIEQUY4GEeXk8dXBfaYSn3dIvg9PpaMXCwDbOyIGt39XOzW'
          'A4jcTwfmVOxqJHmgLQMGm//JVZ6fncTK9Y0Y6GTBpgAAAAAAAAAAAAAAAAAAAAAAAAAA'
          'AAAAAAAAAAAAAAAAAwZGb+UhFzL/7K26csOb57yM5bvF9xJrLEObOkAAAAAAAQIDBAUG'
          'BwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHwMDAAUCiBMAAAMACQMgoQcAAAAAAAICAAEM'
          'AgAAANESEwAAAAAA',
    ),
    (
      'ETH boosted at 2500000002 wei per gas',
      _evmPlan(
        Asset.eth,
        level: NativeFee.boosted,
        price: NativeFee.boosted.adjust(BigInt.from(2000000001)).toInt(),
      ),
      '0xc8d1fa3b5f5ea8dab73c03b4e986077c79bbdbe92087a3a43e6454a280e2841e',
      '0xf86b80849502f902825208947a7a3c3ccfade71330ebbde3a114879cf193d86d88'
          '0de0b6b3a764007b8025a0c54187c0eed9abefc2711ed7d34a6f0f318f9298a7d825'
          'ab8c6935cf881a777fa029544fa70dadd32b658f0b536964a44d6e19b380e4b34d9e'
          '2dec3a1cbe522151',
    ),
    (
      'XRP priority at 17 drops',
      _xrpPlan(0, level: NativeFee.priority, base: 11),
      'FED45C745275AA8328C62BCA3AB7BE648E0C457EEA3238DA6F2597E5069A9F33',
      '120000228000000024055D4A802E00000000201B05F5E1146140000000001312D168'
          '40000000000000117321038B9CB4B509EE2FC6511E3332D32E554F3E715FD2C3FEAC'
          '27D7A952C83025167C7446304402204A19AA0DF566802F4F200E962CC080CDFBD8C2'
          'F84E2F40EC6681E75283EF7745022057640709C2D198E1CC68B43D82089E9C77ECC8'
          '2CD46BF9CF1956749C01E38102811456BA5DD0FFA3214EC4196CC73DBED26EE17F9E'
          'D183149CFAD64507D219F384268396B49592F2D3D9600C',
    ),
    (
      'USDT, 1.250001 on Ethereum',
      _evmPlan(
        Asset.usdt,
        nonce: 37,
        amount: BigInt.from(1250001),
        limit: 85000,
      ),
      '0x45b77f91cc67fb04a6559ef7606d8bb5f673ae67d9e335b9ce4da35de7cdaf27',
      '0xf8a925847735940083014c0894dac17f958d2ee523a2206206994597c13d831ec7'
          '80b844a9059cbb0000000000000000000000007a7a3c3ccfade71330ebbde3a11487'
          '9cf193d86d0000000000000000000000000000000000000000000000000000000000'
          '1312d125a050de4944480446b17a0845a9f91ca7af6f323df5ae433ef269eb023acd'
          'f6587aa0669e1670ab81052766de4657b26d300e7eaef8d43b1f2cd751470275791c'
          '88dd',
    ),
    (
      'USDT, one base unit at the gas price and limit caps',
      _evmPlan(
        Asset.usdt,
        nonce: 128,
        amount: BigInt.one,
        limit: 150000,
        price: 300000000000,
      ),
      '0x75c07917d6b6d76c62ec52ed1a0f87c9fa7133cd6429f57b8b0c718fc82270e7',
      '0xf8ab81808545d964b800830249f094dac17f958d2ee523a2206206994597c13d83'
          '1ec780b844a9059cbb0000000000000000000000007a7a3c3ccfade71330ebbde3a1'
          '14879cf193d86d000000000000000000000000000000000000000000000000000000'
          '000000000125a04be9138c372cdc527d1a3f9fa3cad24dd3a694ed04b43200064732'
          'e4c4b93c9ba0404f02831ee42761ffacc1a9225ba439927351117a4c2b2188641a2b'
          '9ec54e34',
    ),
    (
      'eth',
      _evmPlan(Asset.eth),
      '0xb36381ac4bf747d6d8515d3f9f709638b184c5147ad0e9d7685711c4245ec195',
      '0xf86b808477359400825208947a7a3c3ccfade71330ebbde3a114879cf193d86d88'
          '0de0b6b3a764007b8026a033c0e134d4967aee3ab26e2378b612389b68fb7a292312'
          'f943854404ceefd847a07bb34282919438c384eeb7d45142a470db2ca76b3ab875af'
          'b715942771b86ea2',
    ),
    (
      'bnb',
      _evmPlan(Asset.bnb),
      '0x87dad0e586a5fd5a06de9ec233c8e9d26163542b037c4a420f2890574e5ce5d8',
      '0xf86c808477359400825208947a7a3c3ccfade71330ebbde3a114879cf193d86d88'
          '0de0b6b3a764007b808193a08726eacc98a910be38eba2d34aa6b5aee546acce8180'
          'cd6239804d3938bf3ab8a0136441346e9958b7061a19033cc509f385520d4ee3031f'
          '364bde42bb4fb6be44',
    ),
    (
      'sol',
      _solPlan(),
      '3SQHmgbboQNbFiHYtP424DLSD8ZTrUVbqvJJKdRBWewi9L5wuT2rcKinGJavB3qzLc8T'
          '4o8pPQLjdRwC17C87gu7',
      'AXnwdyWvTMn1sTjtTH3TaMD+L8uiRsKShEhM5xfe5CrgH+W49CzNPOcjssZJEmX3IVap'
          'Kqa4RWIn8ZNB08ZXvwoBAAEDQUY4GEeXk8dXBfaYSn3dIvg9PpaMXCwDbOyIGt39XOzW'
          'A4jcTwfmVOxqJHmgLQMGm//JVZ6fncTK9Y0Y6GTBpgAAAAAAAAAAAAAAAAAAAAAAAAAA'
          'AAAAAAAAAAAAAAAAAAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8BAgIAAQwC'
          'AAAA0RITAAAAAAA=',
    ),
    (
      'xrp',
      _xrpPlan(0),
      '3F4FA1567AD6C2E6B5D881BA52C2A7B77961635A9CE227767CEFB6910356302F',
      '120000228000000024055D4A802E00000000201B05F5E1146140000000001312D168'
          '400000000000000C7321038B9CB4B509EE2FC6511E3332D32E554F3E715FD2C3FEAC'
          '27D7A952C83025167C74473045022100BA25DAA0D89C6B7EE97AA0646A1594A3EE1F'
          '71F488C5AAF4715107B7BF58BE47022008192995007D5D64348FE8AF9DE9111913E7'
          '4C7574F5D89472F29047C440A772811456BA5DD0FFA3214EC4196CC73DBED26EE17F'
          '9ED183149CFAD64507D219F384268396B49592F2D3D9600C',
    ),
    (
      'plain',
      _xrpPlan(null),
      '8717FE210CF7888DBEF1C4F35CD03C8F51CA62FA027EDE320DEBCC2BC9BF4D08',
      '120000228000000024055D4A80201B05F5E1146140000000001312D1684000000000'
          '00000C7321038B9CB4B509EE2FC6511E3332D32E554F3E715FD2C3FEAC27D7A952C8'
          '3025167C7447304502210086A4E0448F00AC0610C10B8DBA2478890C4174B9F76619'
          'D6B3C64C8F6A9C4DB002203C0D1EC8D9C82D470A8D96124724F2C948AF36AC2039A2'
          'F5694403D93B4DEEFA811456BA5DD0FFA3214EC4196CC73DBED26EE17F9ED183149C'
          'FAD64507D219F384268396B49592F2D3D9600C',
    ),
    (
      'maxTag',
      _xrpPlan(0xffffffff),
      '422A5AB869E1808E4562C38D9CFD28388C1E78000905F96B947B9D782FB365A3',
      '120000228000000024055D4A802EFFFFFFFF201B05F5E1146140000000001312D168'
          '400000000000000C7321038B9CB4B509EE2FC6511E3332D32E554F3E715FD2C3FEAC'
          '27D7A952C83025167C74473045022100D8A89A33C92498082462F373E7E90C511959'
          'E6A01EC85FAE1F39B61C28721092022011ACE215E26BCF63791A38A07EA038EBA405'
          '0985D8F6F3C6EB5D3D2600960BD6811456BA5DD0FFA3214EC4196CC73DBED26EE17F'
          '9ED183149CFAD64507D219F384268396B49592F2D3D9600C',
    ),
  ];
  for (final (name, plan, id, payload) in vectors) {
    test(
      'Signed $name transfer and transaction identifier match external SDK',
      () async {
        final raw = _fixture();
        final result = await signNative(raw, plan);
        expect(raw, everyElement(0));
        expect(result.asset, plan.asset);
        expect(result.id, id);
        expect(result.payload, payload);
      },
    );
  }

  test(
    'Reject wrong owner, self, fee mismatch, excess fees and cross-chain fields',
    () async {
      for (final plan in [_evmPlan(Asset.eth), _xrpPlan(null), _solPlan()]) {
        final raw = _fixture(reverse: true);
        await expectLater(signNative(raw, plan), throwsFormatException);
        expect(raw, everyElement(0));
      }
      for (final plan in [
        _evmPlan(Asset.bnb, to: _evm),
        _evmPlan(Asset.eth, fee: BigInt.one),
        _evmPlan(Asset.bnb, price: 10000000001),
        _evmPlan(Asset.eth, tag: 0),
        _solPlan(fee: 0),
        _xrpPlan(-1),
        _xrpPlan(0x100000000),
      ]) {
        await expectLater(signNative(_fixture(), plan), throwsFormatException);
      }
    },
  );
}

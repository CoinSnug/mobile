import 'dart:convert';
import 'dart:typed_data';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter_test/flutter_test.dart';

// Disposable public entropy, also used by native_sign_test.dart. All vectors
// are generated offline with eth-account 0.14.0, eth-abi, xrpl-py 5.2.2,
// solana-py 0.36.10 and solders 0.29.0. No RPC or wallet is involved.
Uint8List _fixture() => Uint8List.fromList(List.generate(32, (i) => i));
const _evm = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const _evmTo = '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d';
const _contract = '0x1111111111111111111111111111111111111111';
const _sol = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
const _solTo = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _source = 'GSpMV7g3LwYkMTXbaDKfX7H26kwFGS5qcA9pEGD9TbFa';
const _source22 = '7xQgGNq3Yyobt8thrFVMZgSXe33aK7xW2Utou9jdL92A';
const _extra = 'p2Yicb86aZig616Eav2VWG9vuXR5mEqhtzshZYBxzsV';
const _destination = '3JBDH9WmSwn3NN81zQkqNZBopYQKSRzW8PkSvFdBmTAT';
const _destination22 = '78AyKCAkbZzeYSNA3r7pvrANqpuSyJ476hU5NvzcE5bo';
const _classic = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _token22 = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const _xrp = 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu';
const _xrpTo = 'rEKpuPLqAFQpspBqvhRTEDaiBii27c2hpJ';
const _issuer = 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh';
const _longCode = '524C555344000000000000000000000000000000';

NativePlan _evmPlan(
  Asset network, {
  Asset? bound,
  String contract = _contract,
  String to = _evmTo,
  String symbol = 'TEST',
  String currency = '',
  int decimals = 6,
  int? limit = 110000,
  int price = 2000000000,
  BigInt? amount,
  BigInt? fee,
  bool trust = false,
  String? program,
  bool custom = true,
}) => NativePlan(
  asset: network,
  token: custom
      ? TokenSpec(
          network: bound ?? network,
          address: contract,
          symbol: symbol,
          decimals: decimals,
          currency: currency,
        )
      : null,
  from: _evm,
  to: to,
  nonce: 7,
  amount: amount ?? BigInt.from(1250001),
  gasLimit: limit,
  gasPrice: BigInt.from(price),
  fee: fee ?? BigInt.from((limit ?? 21000) * price),
  trustSet: trust,
  tokenProgram: program,
);

NativePlan _solPlan({
  String program = _classic,
  String mint = _mint,
  String to = _solTo,
  int decimals = 6,
  int? rent,
  NativeFee level = NativeFee.standard,
  BigInt? amount,
  int? fee,
  Map<String, BigInt>? sources,
  bool custom = true,
}) => NativePlan(
  asset: Asset.sol,
  token: custom
      ? TokenSpec(
          network: Asset.sol,
          address: mint,
          symbol: 'SPL',
          decimals: decimals,
        )
      : null,
  from: _sol,
  to: to,
  amount: amount ?? BigInt.from(1250001),
  level: level,
  fee: BigInt.from(fee ?? 5000 + level.solTip),
  blockhash: '1thX6LZfHDZZKUs92febYZhYRcXddmzfzF2NvTkPNE',
  lastValidHeight: 333,
  tokenProgram: program,
  sources: sources ?? {_source: BigInt.from(1250001)},
  rent: rent == null ? null : BigInt.from(rent),
);

NativePlan _xrpPlan({
  bool trust = false,
  bool custom = true,
  String issuer = _issuer,
  String? to,
  String? currency,
  int? tag,
  int decimals = 96,
  int? rent,
  BigInt? amount,
}) => NativePlan(
  asset: Asset.xrp,
  token: custom
      ? TokenSpec(
          network: Asset.xrp,
          address: issuer,
          symbol: 'TEST',
          decimals: decimals,
          currency: currency ?? (trust ? _longCode : 'UsD'),
        )
      : null,
  trustSet: trust,
  from: _xrp,
  to: to ?? (trust ? issuer : _xrpTo),
  nonce: 90000000,
  amount:
      amount ??
      (trust
          ? BigInt.from(10).pow(101)
          : BigInt.from(1250001) * BigInt.from(10).pow(90)),
  lastLedger: 100000020,
  tag: tag,
  fee: BigInt.from(12),
  rent: rent == null ? null : BigInt.from(rent),
);

Future<void> _verify(NativePlan plan, String id, String payload) async {
  final fixture = _fixture();
  final wire = await signNative(fixture, plan);
  expect(fixture, everyElement(0));
  expect(wire.asset, plan.asset);
  expect(wire.id, id);
  expect(wire.payload, payload);
  if (plan.asset == Asset.sol) {
    expect(base64Decode(payload).sublist(65), solanaTokenMessage(plan));
  }
}

Future<void> _reject(Iterable<NativePlan> plans) async {
  for (final p in plans) {
    final fixture = _fixture();
    await expectLater(signNative(fixture, p), throwsFormatException);
    expect(fixture, everyElement(0));
  }
}

void main() {
  test('ERC-20 on Ethereum and BEP-20 on BSC match signed transfer vectors', () async {
    await _verify(
      _evmPlan(Asset.eth),
      '0x6c9fbc3a4a734239d2fdf2807cfa2a59077edc432fa8c902c10f33b5a745fcfe',
      '0xf8a90784773594008301adb094111111111111111111111111111111111111111180b8'
          '44a9059cbb0000000000000000000000007a7a3c3ccfade71330ebbde3a114879cf193d8'
          '6d00000000000000000000000000000000000000000000000000000000001312d126a00a'
          '6e9da58ef5aaeed1722d115a8f6f9d4191c80403fb65121b3a8afb712534cca06f503293'
          '756b87f784484c7c771db20185bfc4b805b71dcfd3d3f85b72f70681',
    );
    await _verify(
      _evmPlan(Asset.bnb),
      '0xc367b4827e7970e37af22761938b00941ac0eb0e17b4b59196f20ea21bcf3494',
      '0xf8aa0784773594008301adb094111111111111111111111111111111111111111180b8'
          '44a9059cbb0000000000000000000000007a7a3c3ccfade71330ebbde3a114879cf193d8'
          '6d00000000000000000000000000000000000000000000000000000000001312d18193a0'
          'cbd4fd2773b3bad0ed5eb5ce3b361cfbab382d589e9b1423d99a465f79d2c560a04c405a'
          'fa6a4c53962158b786bfe4336ce91869dddb01b35570e86cb2dab56581',
    );
  });
  test(
    'Token fees use the network cap and match the precise gas budget',
    () async {
      expect(maxTokenFee(Asset.eth), BigInt.from(90000000000000000));
      expect(maxTokenFee(Asset.bnb), BigInt.from(3000000000000000));
      expect(maxTokenFee(Asset.xrp), maxNativeFee(Asset.xrp));
      expect(maxTokenFee(Asset.sol), maxNativeFee(Asset.sol));
      expect(() => maxTokenFee(Asset.btc), throwsFormatException);
      expect(() => maxTokenFee(Asset.usdt), throwsFormatException);
      await _reject([
        _evmPlan(Asset.eth, limit: null),
        _evmPlan(Asset.eth, limit: 20999),
        _evmPlan(Asset.bnb, limit: 300001),
        _evmPlan(Asset.eth, price: 300000000001),
        _evmPlan(Asset.bnb, price: 10000000001),
        _evmPlan(Asset.bnb, fee: BigInt.one),
        _evmPlan(Asset.eth, amount: BigInt.one << 256),
        _evmPlan(Asset.eth, amount: BigInt.zero),
      ]);
    },
  );
  test(
    'Signer rejects mixed networks, duplicate USDT and unreviewed fields',
    () async {
      await _reject([
        _evmPlan(Asset.bnb, bound: Asset.eth),
        _evmPlan(Asset.eth, contract: usdtContract),
        _evmPlan(Asset.usdt, contract: usdtContract),
        _evmPlan(Asset.eth, contract: _evm),
        _evmPlan(Asset.eth, contract: _evmTo),
        _evmPlan(Asset.eth, contract: _xrp),
        _evmPlan(Asset.eth, to: _evm),
        _evmPlan(Asset.eth, symbol: 'BAD LABEL'),
        _evmPlan(Asset.eth, decimals: 256),
        _evmPlan(Asset.eth, currency: 'USD'),
        _evmPlan(Asset.eth, trust: true),
        _evmPlan(Asset.bnb, program: _classic),
        _evmPlan(Asset.bnb, custom: false, limit: null, program: _classic),
      ]);
    },
  );
  test('XRPL Payment commits exact SendMax, issued amount and destination tag', () async {
    await _verify(
      _xrpPlan(tag: 0xffffffff),
      '47B176B9B6E0E8AE1A81684658C412C5696E33409B6D43677AC7A07A27659103',
      '120000228000000024055D4A802EFFFFFFFF201B05F5E11461D48470DE8992EA00000000'
          '0000000000000000005573440000000000B5F762798A53D543A014CAF8B297CFF8F2F937'
          'E868400000000000000C69D48470DE8992EA000000000000000000000000005573440000'
          '000000B5F762798A53D543A014CAF8B297CFF8F2F937E87321038B9CB4B509EE2FC6511E'
          '3332D32E554F3E715FD2C3FEAC27D7A952C83025167C7446304402207BCA1C6B9D920DA5'
          'EDCD37A3FAA14C83DEAACF618D54C3A07C358BF16B95CB0002205CAD6CA36F7BCA695248'
          '2D3A3C441B0C7ECCE1CACD272D86CDC4398360A54196811456BA5DD0FFA3214EC4196CC7'
          '3DBED26EE17F9ED183149CFAD64507D219F384268396B49592F2D3D9600C',
    );
  });
  test('TrustSet is a canonical NoRipple limit, without a payment destination', () async {
    await _verify(
      _xrpPlan(trust: true, rent: 200000),
      'B1B246B447DDA9C99470076E0F0AB7FFFFEA812184ACF7820D8BDE94CBAF7C70',
      '120014228002000024055D4A80201B05F5E11463D5C38D7EA4C68000524C555344000000'
          '000000000000000000000000B5F762798A53D543A014CAF8B297CFF8F2F937E868400000'
          '000000000C7321038B9CB4B509EE2FC6511E3332D32E554F3E715FD2C3FEAC27D7A952C8'
          '3025167C74473045022100FCB52D4B2EC395FF61243F195B76B4D24D47A3CE7F91BC0E1A'
          '7576E7461727F102201B50DAF8506B78D582D37F4D6E7D089E7685C7D51DD32EF5FCF854'
          'F9A2ADDE27811456BA5DD0FFA3214EC4196CC73DBED26EE17F9ED1',
    );
    await _reject([
      _xrpPlan(trust: true, custom: false, amount: BigInt.one),
      _xrpPlan(trust: true, tag: 0),
      _xrpPlan(trust: true, to: _xrpTo),
      _xrpPlan(trust: true, issuer: _xrp),
      _xrpPlan(trust: true, rent: -1),
      _xrpPlan(trust: true, rent: 10000001),
      _xrpPlan(rent: 200000),
      _xrpPlan(to: _issuer),
      _xrpPlan(issuer: _xrp),
      _xrpPlan(issuer: _evm),
    ]);
  });
  test(
    'Issued tokens reject precision loss, native codes, and invalid tags',
    () async {
      final ten = BigInt.from(10);
      await _reject([
        _xrpPlan(amount: ten.pow(15) - BigInt.one),
        _xrpPlan(amount: ten.pow(16) + BigInt.one),
        _xrpPlan(amount: ten.pow(192)),
        _xrpPlan(amount: BigInt.zero),
        _xrpPlan(currency: 'XRP'),
        _xrpPlan(currency: '0000000000000000000000005852500000000000'),
        _xrpPlan(currency: '0000000000000000000000000000000000000000'),
        _xrpPlan(currency: 'A_B'),
        _xrpPlan(decimals: 6),
        _xrpPlan(tag: 0x100000000),
        _xrpPlan(tag: -1),
      ]);
    },
  );
  test('Associated addresses are bound to owner, mint and token program', () {
    expect(associatedTokenAddress(_sol, _mint, _classic), _source);
    expect(associatedTokenAddress(_solTo, _mint, _classic), _destination);
    expect(associatedTokenAddress(_sol, _mint, _token22), _source22);
    expect(associatedTokenAddress(_solTo, _mint, _token22), _destination22);
    expect(
      () => associatedTokenAddress(_sol, _mint, _extra),
      throwsFormatException,
    );
    expect(
      () => associatedTokenAddress(_source, _mint, _classic),
      throwsFormatException,
    );
    expect(
      () => associatedTokenAddress(_sol, _classic, _classic),
      throwsFormatException,
    );
  });
  test('SPL TransferChecked to existing ATA matches SDK and fee message', () async {
    await _verify(
      _solPlan(),
      '3wZDqQdcxzM8RMZWgstNAgoizdGY56EUA6qLarYXSfVJtGcHCB6CG6Pw8GNvY2oQs6U7mRGqXRbkJwNonu4jbBBA',
      'AZMUo7cV4y4a2xCxc4QJtuTuLMDAw6v87svNhe/k5ShE4EsTw+jA8fw/HbHA9UomUc4lIqTH'
          '45r7gCTPwjpEogUBAAIFQUY4GEeXk8dXBfaYSn3dIvg9PpaMXCwDbOyIGt39XOwiHctEK4D7'
          'DAKymE/SvBKIGDmMOfNBZkbRC/btk8ZezOV8XdWGTRxAm+92Bt0O8CTIiNqrJzK3bXcGmqzi'
          'c9dlBt324ddloZPZy+FGzut5rBy0he1fWzeROoz1hX7/AKnG+nrzvtutOj1l82qryXQxsbvk'
          'wtL24OR8pgIDRS9dYQABAgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fAQMEAgQBAAoM'
          '0RITAAAAAAAG',
    );
    expect(
      solanaTokenMessage(_solPlan(fee: 0)),
      solanaTokenMessage(_solPlan()),
    );
    expect(() => solanaMessage(_solPlan()), throwsFormatException);
    expect(() => solanaMessage(_solPlan(custom: false)), throwsFormatException);
  });
  test('Token-2022 combines two sources, priority fee and idempotent creation', () async {
    final p = _solPlan(
      program: _token22,
      rent: 2074080,
      level: NativeFee.priority,
      sources: {_source22: BigInt.from(1250000), _extra: BigInt.one},
    );
    await _verify(
      p,
      '4NFgXtesvXk2YWoUR7BFLAkUWN87cBCvSVCMX9rayKTLgTpybCctjgC1rgbrMKhRyo866eKHahsFXXsf8KMRvGu',
      'AQLnMIgfot1D0Mw5z1qvwMKuO9VgPSljg8g6luwIMWqPK9dSTrJqqoy8/IApI66bCOmxWeM1'
          'Cj/AAXmLoROtWw4BAAYKQUY4GEeXk8dXBfaYSn3dIvg9PpaMXCwDbOyIGt39XOwMDAwMDAwM'
          'DAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDFr8dh0uVerr9HgHXdzJ0FIToxZWYNX357yho1fd'
          'rLwKZ1fWdBsH9hXUW4yVSIPIT4WicLyBhjGqtpdHiDTwUNsAAAAAAAAAAAAAAAAAAAAAAAAA'
          'AAAAAAAAAAAAAAAAAAMGRm/lIRcy/+ytunLDm+e8jOW7xfcSayxDmzpAAAAABt324e51j94Y'
          'Ql285GzN2rYa/E2DuQ0n/r35KNihi/yMlyWPTiSJ8bs9ECkUjg2DC1oTmdr/EIQEjnvY2+n4'
          'Wcb6evO+2606PWXzaqvJdDGxu+TC0vbg5HymAgNFL11h1gOI3E8H5lTsaiR5oC0DBpv/yVWe'
          'n53EyvWNGOhkwaYAAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHwUFAAUCQA0DAAUA'
          'CQPUMAAAAAAAAAcGAAIJCAQGAQEGBAMIAgAKDNASEwAAAAAABgYEAQgCAAoMAQAAAAAAAAAG',
    );
  });
  test(
    'SPL rejects account aliasing, changed totals, invalid rent and programs',
    () async {
      final units = BigInt.from(1250001);
      for (final plan in [
        _solPlan(sources: {}),
        _solPlan(program: _extra),
        _solPlan(mint: _sol),
        _solPlan(to: _source),
        _solPlan(rent: -1),
        _solPlan(rent: 5000001),
        _solPlan(decimals: -1),
        _solPlan(decimals: 256),
        _solPlan(fee: 6250),
        _solPlan(
          amount: BigInt.one << 64,
          sources: {_source: BigInt.one << 64},
        ),
        _solPlan(sources: {_source: units, _extra: BigInt.zero}),
        _solPlan(sources: {_source: units - BigInt.one}),
        _solPlan(
          sources: {for (var i = 0; i < 7; i++) i.toString(): BigInt.one},
        ),
        for (final alias in [
          _destination,
          _sol,
          _solTo,
          _mint,
          _classic,
          _token22,
          _evm,
        ])
          _solPlan(sources: {alias: units}),
      ]) {
        expect(() => solanaTokenMessage(plan), throwsFormatException);
      }
      await _reject([_solPlan(custom: false), _solPlan(fee: 0)]);
    },
  );
}

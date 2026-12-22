"""Exercise concurrent sends on an offline Bitcoin Core 29 regtest node.

The signer uses a public fixture. Only this temporary node receives payments.
"""
import json
import re
import runpy
import subprocess
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
if len(sys.argv) != 3 or sys.argv[1] not in ('ios-wallet', 'android-wallet'):
    raise SystemExit('Pass android-wallet or ios-wallet, followed by the Core 29 bin folder.')
app = here.parent / sys.argv[1]
core = runpy.run_path(str(here / 'regtest.py'))
satoshis = core['satoshis']
require = core['require']


def dart(*args):
    return subprocess.check_output(
        ['dart', 'run', 'tool/local_sign.dart', *args], text=True, cwd=app
    ).strip()


def little(n):
    return n.to_bytes(8, 'little').hex()


script = dart()
require(re.fullmatch(r'0014[0-9a-f]{40}', script), 'Unexpected wallet script')
with core['node'](Path(sys.argv[2]).resolve()) as rpc:
    network = json.loads(rpc('getnetworkinfo'))
    require(network['networkactive'] is False and network['connections'] == 0,
            'Expected an isolated node')

    def mine(tx):
        tip = json.loads(rpc('generateblock', 'raw(51)', json.dumps(tx)))['hash']
        return json.loads(rpc('getblock', tip, 1))['tx']

    def fund(source):
        return ('0200000001' + bytes.fromhex(source)[::-1].hex()
                + '0000000000ffffffff02' + little(100000) + '16' + script
                + little(5000000000 - 101000) + '015100000000')

    def pool(*expected):
        ids = json.loads(rpc('getrawmempool'))
        require(sorted(ids) == sorted(expected), 'Unexpected regtest mempool')

    def payment(source, index, amount, fee, change, *mode):
        txid, wire = json.loads(dart(source, *mode))
        check = json.loads(rpc('testmempoolaccept', json.dumps([wire])))[0]
        require(check['allowed'] and check['txid'] == txid
                and satoshis(check['fees']['base']) == fee, 'Payment or fee mismatch')
        decoded = json.loads(rpc('decoderawtransaction', wire))
        inputs = [(v['txid'], v['vout']) for v in decoded['vin']]
        require(inputs == [(source, index)], 'Incorrect funding output')
        outputs = decoded['vout']
        require(len(outputs) == (2 if change else 1)
                and satoshis(outputs[0]['value']) == amount, 'Incorrect recipient amount')
        if change:
            require(outputs[1]['scriptPubKey']['hex'] == script
                    and satoshis(outputs[1]['value']) == change, 'Incorrect change')
        require(rpc('sendrawtransaction', wire) == txid, 'Local submission failed')
        return txid

    first = mine([])[0]
    second = mine([])[0]
    for _ in range(99):
        mine([])
    a, b = mine([fund(first), fund(second)])[1:]
    parent = payment(a, 0, 5000, 284, 94716)
    pool(parent)

    # Reusing that same confirmed input for Max must not replace this payment.
    conflict, wire = json.loads(dart(a, 'max'))
    check = json.loads(rpc('testmempoolaccept', json.dumps([wire])))[0]
    require(conflict != parent and check['txid'] == conflict
            and check['allowed'] is False, 'Conflicting spend unexpectedly accepted')
    pool(parent)
    independent = payment(b, 0, 99778, 222, 0, 'max')
    pool(parent, independent)
    child = payment(parent, 1, 7000, 284, 87432, 'change')
    pool(parent, independent, child)
    print('Three payments pending together. Conflicting input rejected.')

    # Confirm the second payment first. The other two must remain pending.
    for txid, remaining in [(independent, (parent, child)), (parent, (child,)), (child, ())]:
        require(mine([txid])[1:] == [txid], 'Unexpected mined transaction')
        pool(*remaining)
    scan = json.loads(rpc('scantxoutset', 'start', json.dumps([f'raw({script})'])))
    unspent = [(u['txid'], u['vout'], satoshis(u['amount'])) for u in scan['unspents']]
    require(scan['success'] and unspent == [(child, 1, 87432)]
            and satoshis(scan['total_amount']) == 200000 - 5000 - 99778 - 7000 - 284 - 222 - 284,
            'CoinSnug fixture balance does not reconcile')
    print('Independent, parent and change payments confirmed. 87,432 sats remain. No peers.')

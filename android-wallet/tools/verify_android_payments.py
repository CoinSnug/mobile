"""CS-04. Independent Android review-to-output comparisons, Python 3.9+.

Without options only the comparison rules run on synthetic decoded records.
--core /path/to/bitcoin-29/bin additionally runs a fresh, offline regtest chain
and the Android Flutter review screen with mock storage, approval and transport.
No username, wallet, address or private data can be supplied to this runner.
"""
import argparse
from copy import deepcopy
from dataclasses import dataclass, replace
from decimal import Decimal
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

APP = Path(__file__).resolve().parents[1]
# Support both packaged Windows projects and the combined review repository.
# Synthetic comparisons do not require Core or any external helper.
def core_helper():
    choices = (APP / "tools" / "regtest.py", APP / "scripts" / "regtest.py",
               APP.parent / "tools" / "regtest.py")
    helper = next((path for path in choices if path.exists()), None)
    require(helper is not None and helper.is_file() and not helper.is_symlink(),
            "Missing the reviewed CoinSnug regtest helper")
    raw = helper.read_bytes().replace(b"\r\n", b"\n")
    require(sha256(raw).hexdigest() ==
            "a61ed48ee71c3b1e79e1c2e0b489bac1a31d134eede1789eaec12cd267f48a97",
            "Unexpected regtest helper")
    # Execute only the in-memory bytes checked above.
    util = {"__name__": "coinsnug_regtest", "__file__": str(helper)}
    exec(compile(raw, str(helper), "exec"), util)
    return util["node"]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def satoshis(amount):
    value = Decimal(amount) * 100_000_000
    require(value.is_finite() and value == value.to_integral_value(), "Incorrect amount")
    return int(value)


# Fixed public test vectors. Never obtain the expected scripts from CoinSnug.
# The fixture pair matches test/wallet_test.dart. The other scripts are the
# independent address examples from the published Base58 and witness vectors.
OWNER = "001487ed12b988403af67cf36ea58b7454ab5d165ab4"
DESTINATIONS = {
    "native": ("bc1qp8eaefs2twc9y5fagtc2d3jm7vtk4u76yudl2k",
               "001409f3dca60a5bb052513d42f0a6c65bf3176af3da"),
    "legacy": ("1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa",
               "76a91462e907b15cbf27d5425399ebf6f0fb50ebb88f1888ac"),
    "nested": ("3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy",
               "a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb87"),
    "witness": ("bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3",
                "00201863143c14c5166804bd19203356da136c985678cd4d27a1b8c6329604903262"),
    "taproot": ("bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0",
                "512079be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798"),
}


@dataclass(frozen=True)
class Approval:
    destination: str
    amount: int
    fee: int
    change: int
    inputs: tuple[tuple[str, int, int], ...]  # TXID, vout, value in satoshis

    @property
    def debit(self):
        return self.amount + self.fee

    def labels(self):
        def btc(sats):
            return f"{Decimal(sats) / 100000000:.8f}".rstrip("0").rstrip(".") + " BTC"
        return [DESTINATIONS[self.destination][0], btc(self.amount),
                btc(self.fee), btc(self.debit)]


def approvals(funding):
    require(len(funding) == len(set(funding)) == 8, "Expected eight distinct test outputs")
    refs = [(tid, 0, 100000) for tid in funding]
    # Independent expected debits at 2 sat/vB. Match equal-value inputs by TXID.
    return {
        "native": Approval("native", 5000, 284, 94716, (refs[0],)),
        "legacy": Approval("legacy", 120000, 428, 79572, tuple(sorted(refs[1:3]))),
        "nested": Approval("nested", 199638, 362, 0, tuple(sorted(refs[3:5]))),
        "witness": Approval("witness", 6000, 308, 93692, (refs[5],)),
        "taproot": Approval("taproot", 120000, 446, 79554, tuple(sorted(refs[6:8]))),
    }


def compare(expected, decoded, observed_id, fee, prevouts, labels):
    """Compare UI values and independent expectation to Core's actual decode."""
    require(labels == expected.labels(), "Approval screen changed")
    require(decoded["txid"] == observed_id and decoded["version"] == 2
            and decoded["locktime"] == 0, "Transaction identity or header mismatch")
    require(len(decoded["vin"]) == len(prevouts) == len(expected.inputs), "Input count")
    total = 0
    for vin, prevout, (tid, index, value) in zip(decoded["vin"], prevouts, expected.inputs):
        require((vin["txid"], vin["vout"]) == (tid, index), "Input outpoint")
        require(vin["sequence"] == 0xffffffff and vin["scriptSig"]["hex"] == "",
                "Unexpected input format")
        witness = vin["txinwitness"]
        require(len(witness) == 2 and witness[0].endswith("01"), "Expected SIGHASH_ALL")
        require(prevout["scriptPubKey"]["hex"] == OWNER and
                satoshis(prevout["value"]) == value, "Funding script or value mismatch")
        total += value
    outputs = [(DESTINATIONS[expected.destination][1], expected.amount)]
    if expected.change:
        outputs.append((OWNER, expected.change))
    require(len(decoded["vout"]) == len(outputs), "Unexpected output count")
    paid = 0
    for i, (script, value) in enumerate(outputs):
        actual = decoded["vout"][i]
        require(actual["n"] == i and actual["scriptPubKey"]["hex"] == script,
                "Wrong recipient script" if i == 0 else "Wrong change script")
        require(satoshis(actual["value"]) == value, "Incorrect output amount")
        paid += value
    require(fee == expected.fee == total - paid, "Fee mismatch")
    require(expected.debit == total - expected.change, "Total debit mismatch")


def check_matcher():
    """Only tests the comparator. No signatures, Core calls or app execution."""
    def output(n, script, value):
        return {"n": n, "scriptPubKey": {"hex": script},
                "value": str(Decimal(value) / 100000000)}

    rows = approvals([f"{j + 1:064x}" for j in range(8)])
    total = 0
    for case, plan in rows.items():
        args = dict(expected=plan, observed_id="a"*64, fee=plan.fee, labels=plan.labels(),
                    prevouts=[output(i, OWNER, v) for _, i, v in plan.inputs],
                    decoded=dict(txid="a"*64, version=2, locktime=0, vin=[
                        dict(txid=t, vout=i, sequence=0xffffffff,
                             scriptSig={"hex": ""}, txinwitness=["placeholder01", "dummy"])
                        for t, i, _ in plan.inputs],
                        vout=[output(0, DESTINATIONS[case][1], plan.amount)]))
        if plan.change:
            args["decoded"]["vout"].append(output(1, OWNER, plan.change))
        compare(**args)
        total += 1

        def rejected(obj, reason):
            try:
                compare(**obj)
            except ValueError as exc:
                require(str(exc) == reason, "Unexpected reason for rejected test fixture")
                return
            raise AssertionError("Comparator accepted a mismatch: " + reason)

        # Change both the expected record and its matching review labels.
        # The unsigned approval must disagree with the decoded bytes alone.
        new = "legacy" if case == "native" else "native"
        other = replace(plan, destination=new)
        rejected(dict(args, expected=other, labels=other.labels()), "Wrong recipient script")
        other = replace(plan, amount=plan.amount+1)
        rejected(dict(args, expected=other, labels=other.labels()), "Incorrect output amount")
        rejected(dict(args, fee=plan.fee+1), "Fee mismatch")
        bad = deepcopy(args)
        bad["labels"][3] = "1 BTC"
        rejected(bad, "Approval screen changed")
        bad = deepcopy(args)
        bad["decoded"]["vout"].append(output(2, OWNER, 1000))
        rejected(bad, "Unexpected output count")
        bad = deepcopy(args)
        bad["decoded"]["vin"][-1]["vout"] += 1
        rejected(bad, "Input outpoint")
        bad = deepcopy(args)
        bad["prevouts"][-1]["value"] = "0.0001"
        rejected(bad, "Funding script or value mismatch")
        bad = deepcopy(args)
        bad["decoded"]["vin"][0]["txinwitness"][0] = "placeholder02"
        rejected(bad, "Expected SIGHASH_ALL")
        rejected(dict(args, observed_id="f"*64), "Transaction identity or header mismatch")
        total += 9
        if plan.change:
            bad = deepcopy(args)
            bad["decoded"]["vout"][1]["scriptPubKey"]["hex"] = DESTINATIONS[new][1]
            rejected(bad, "Wrong change script")
            total += 1
    print(f"{total} synthetic checks passed (5 valid cases and {total-5} rejected mismatches).")


def isolated(rpc):
    network = json.loads(rpc("getnetworkinfo"))
    chain = json.loads(rpc("getblockchaininfo"))
    require(chain["chain"] == "regtest" and network["networkactive"] is False and
            network["connections"] == 0, "Expected offline regtest with zero peers")


def invoke(tool, *args):
    # Resolve flutter.bat and dart.bat on Windows without a shell lookup.
    executable = shutil.which(tool)
    require(executable is not None, f"Missing {tool} on PATH")
    env = dict(os.environ, CI="true", BOT="true",
               FLUTTER_SUPPRESS_ANALYTICS="true", DART_SUPPRESS_ANALYTICS="true")
    for name in ("CS_BTC_FILE", "CS_BTC_PASS"):
        env.pop(name, None)
    return subprocess.check_output([executable, *args], cwd=APP, env=env,
                                   encoding="utf-8", errors="replace",
                                   timeout=300, stdin=subprocess.DEVNULL).strip()


def review_cases(rows):
    # The mocked transport captures the exact application wire and its review.
    # No secrets or wallet backups are ever written to the handoff directory.
    build = APP / "build"
    build.mkdir(exist_ok=True)
    require(not build.is_symlink(), "Refusing a linked build directory")
    with tempfile.TemporaryDirectory(dir=build, prefix="cs04-") as tmp:
        path = Path(tmp)
        data = {name: [t for t, _, _ in exp.inputs] for name, exp in rows.items()}
        (path / "funding.json").write_text(json.dumps(data), encoding="ascii")
        invoke("flutter", "--no-version-check", "test", "--no-pub", "--concurrency=1",
               f"--dart-define=CS04_RUN={path.name}", "test/approved_outputs_test.dart")
        records = {}
        for case in rows:
            response = path / (case + ".json")
            require(response.is_file() and not response.is_symlink(), "Missing widget evidence")
            records[case] = json.loads(response.read_text(encoding="ascii"))
        return records


def regtest(rpc, *, widget):
    def mine(txs):
        tip = json.loads(rpc("generateblock", "raw(51)", json.dumps(txs)))["hash"]
        return json.loads(rpc("getblock", tip, 1))["tx"]

    def fund(tid):
        def le(n):
            return n.to_bytes(8, "little").hex()
        return ("0200000001" + bytes.fromhex(tid)[::-1].hex() + "0000000000ffffffff02"
                + le(100000) + "16" + OWNER + le(5000000000 - 101000) + "015100000000")

    def sign(*args):
        isolated(rpc)
        return json.loads(invoke("dart", "tool/local_sign.dart", *args))

    def pool(*txids):
        require(sorted(json.loads(rpc("getrawmempool"))) == sorted(txids), "Unexpected mempool")

    def submit(plan, tid, wire, labels):
        isolated(rpc)
        require(re.fullmatch(r"[a-f0-9]{64}", tid) and
                re.fullmatch(r"[a-f0-9]{100,8192}", wire), "Invalid fixture data")
        prevouts = []
        for source, index, _ in plan.inputs:
            result = rpc("gettxout", source, index, "true")
            require(result, "Funding output absent")
            prevouts.append(json.loads(result))
        check = json.loads(rpc("testmempoolaccept", json.dumps([wire])))[0]
        require(check["allowed"] is True and check["txid"] == tid,
                "Core rejected signed test transaction or ID")
        decoded = json.loads(rpc("decoderawtransaction", wire))
        compare(plan, decoded, tid, satoshis(check["fees"]["base"]), prevouts, labels)
        isolated(rpc)
        require(rpc("sendrawtransaction", wire) == tid, "Local test submission failed")
        return tid

    isolated(rpc)
    if widget:
        # Distinct regtest outpoints per case. Each mock explorer presents
        # only that case's inputs. Core checks their actual existence and value.
        sources = [mine([])[0] for _ in range(8)]
        for _ in range(99):
            mine([])
        plans = approvals(mine([fund(tid) for tid in sources])[1:])
        isolated(rpc)
        captured = review_cases(plans)
        submitted = []
        for case, plan in plans.items():
            record = captured[case]
            submitted.append(submit(plan, record["txid"], record["wire"], record["labels"]))
        pool(*submitted)
        require(sorted(mine(submitted)[1:]) == sorted(submitted), "Missing UI payment")
        pool()
        isolated(rpc)
        print("All five Android Flutter review cases matched Core and confirmed locally.")
        return

    first, second = mine([])[0], mine([])[0]
    for _ in range(99):
        mine([])
    a, b = mine([fund(first), fund(second)])[1:]
    parent = Approval("native", 5000, 284, 94716, ((a, 0, 100000),))
    tid = submit(parent, *sign(a), parent.labels())
    pool(tid)
    conflict, wire = sign(a, "max")
    rejected = json.loads(rpc("testmempoolaccept", json.dumps([wire])))[0]
    require(conflict != tid and rejected["txid"] == conflict and
            rejected["allowed"] is False, "Unexpected conflict result")
    pool(tid)
    sweep = Approval("native", 99778, 222, 0, ((b, 0, 100000),))
    other = submit(sweep, *sign(b, "max"), sweep.labels())
    pool(tid, other)
    child = Approval("native", 7000, 284, 87432, ((tid, 1, 94716),))
    last = submit(child, *sign(tid, "change"), child.labels())
    pool(tid, other, last)
    for txid, pending in [(other, (tid, last)), (tid, (last,)), (last, ())]:
        require(mine([txid])[1:] == [txid], "Unexpected mined transaction")
        pool(*pending)
    scan = json.loads(rpc("scantxoutset", "start", json.dumps([f"raw({OWNER})"])))
    balance = [(u["txid"], u["vout"], satoshis(u["amount"])) for u in scan["unspents"]]
    require(scan["success"] and balance == [(last, 1, 87432)] and
            satoshis(scan["total_amount"]) == 87432, "Fixture balance mismatch")
    print("Parent, sweep, conflict and child checks passed. Closing balance 87,432 sats.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--core", type=Path, help="Trusted local Core 29 bin directory")
    args = parser.parse_args()
    check_matcher()
    if args.core is None:
        print("NOT RUN: Flutter and Core. Provide --core to run the integrated checks.")
        return
    for binary in ("flutter", "dart"):
        require(shutil.which(binary), f"Missing {binary} on PATH")
    require((APP / ".dart_tool/package_config.json").is_file(),
            "Run flutter pub get --offline --enforce-lockfile first")
    node = core_helper()
    for use_widget in (False, True):
        with node(args.core.resolve()) as rpc:
            regtest(rpc, widget=use_widget)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError, KeyError, TypeError) as error:
        raise SystemExit(f"Payment checks stopped: {error}") from None

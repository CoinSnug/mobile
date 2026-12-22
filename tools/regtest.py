"""Offline node helper from CoinSnug 11.83. No public peers or Core wallet."""
import base64
import http.client
import secrets
import time
from contextlib import contextmanager
from decimal import Decimal
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import tempfile


GENESIS = "0f9188f13cb7b2c71f2a335e3a4fc328bf5beb436012afca590b1a11466e2206"

def require(ok, message):
    if not ok:
        raise ValueError(message)


_HOST = "127.0.0.1"
_START_SECONDS = 60
_MAX_REPLY = 4_000_000
_ARRAYS = {"generateblock": 1, "scantxoutset": 1,
           "gettxspendingprevout": 0, "testmempoolaccept": 0}
_FLAGS = {"generateblock": 2, "gettxout": 2, "getrawmempool": 0}
_METHODS = {"getblockchaininfo", "getnetworkinfo", "getblockhash", "getblock",
            "getbestblockhash", "getchaintips", "setmocktime", "submitblock", "invalidateblock", "reconsiderblock",
            "savemempool", "importmempool", "sendrawtransaction", "getrawtransaction", "decoderawtransaction", "stop", *_ARRAYS, *_FLAGS}


class _Starting(ValueError):
    """Only the initial read-only readiness loop may retry these failures."""


def _params(method, values):
    # Convert only typed options from the original replay helpers. Do not
    # interpret a transaction, descriptor or block hash as JSON.
    require(method in _METHODS, "N10 Unexpected local request.")
    args = list(values)
    if method == "getrawtransaction":
        require(len(args) == 1 and isinstance(args[0], str) and re.fullmatch("[0-9a-f]{64}", args[0]),
                "N10 Expected one local transaction ID.")
    if method in ("invalidateblock", "reconsiderblock"):
        require(len(args) == 1 and isinstance(args[0], str) and re.fullmatch("[0-9a-f]{64}", args[0]),
                "N10 Expected a single local block hash.")
    if method in _ARRAYS:
        i = _ARRAYS[method]
        require(len(args) > i and isinstance(args[i], str), "N10 Missing array.")
        args[i] = json.loads(args[i])
        require(isinstance(args[i], list), "N10 Expected array.")
    if method in _FLAGS and len(args) > _FLAGS[method]:
        i = _FLAGS[method]
        require(args[i] in ("true", "false"), "N10 Invalid local option.")
        args[i] = args[i] == "true"
    return args


def _rpc(port, auth, method, values=(), timeout=10):
    # A newly opened direct connection has no proxy, redirect or CLI parsing.
    token = secrets.token_hex(12)
    payload = json.dumps({"jsonrpc": "2.0", "id": token, "method": method,
                          "params": _params(method, values)}).encode("ascii")
    conn = http.client.HTTPConnection(_HOST, port, timeout=timeout)
    try:
        conn.request("POST", "/", payload, {"Content-Type": "application/json",
                     "Authorization": auth, "Connection": "close"})
        response = conn.getresponse()
        if response.status == 401:
            raise _Starting("N04 Core did not accept the temporary session cookie.")
        if response.status == 403:
            raise ValueError("N05 Core refused local access. Only IPv4 loopback is used.")
        require(response.status in (200, 500),
                f"N06 Local {method} returned HTTP {response.status}.")
        raw = response.read(_MAX_REPLY + 1)
    finally:
        conn.close()
    require(len(raw) <= _MAX_REPLY, "N06 Local reply too large.")
    try:
        body = json.loads(raw, parse_float=Decimal)
    except (ValueError, UnicodeError):
        raise ValueError(f"N06 Invalid JSON from local {method}.") from None
    require(isinstance(body, dict) and body.get("jsonrpc") == "2.0" and
            body.get("id") == token, f"N06 Unexpected reply to local {method}.")
    if "error" in body:
        err = body["error"]
        code = err.get("code") if isinstance(err, dict) else None
        if code == -28:
            raise _Starting("N07 Core is still loading its temporary chain.")
        number = code if type(code) is int else "unknown"
        raise ValueError(f"N08 Local {method} failed with Core code {number}.")
    require(response.status == 200 and "result" in body,
            f"N06 Missing local {method} result.")
    return body["result"]


def _authorization(path):
    try:
        with path.open("rb") as stream:
            cookie = stream.read(257).strip()
    except (FileNotFoundError, PermissionError):
        raise _Starting("N02 Waiting for Core's temporary session cookie.") from None
    if not re.fullmatch(rb"__cookie__:[0-9a-f]{64}", cookie):
        raise _Starting("N02 Core's temporary session cookie is incomplete.")
    return "Basic " + base64.b64encode(cookie).decode("ascii")


def _exit_reason(folder, code):
    # Never expose raw diagnostics, user paths or authentication material.
    hint = "Check that the trusted Core 29 program can run in a writable temporary folder."
    for path in (folder / "startup.log", folder / "regtest" / "debug.log"):
        try:
            with path.open("rb") as stream:
                stream.seek(max(0, path.stat().st_size - 32768))
                log = stream.read(32768).lower()
        except OSError:
            continue
        for needle, message in (
            (b"failed to bind", "The private RPC port was busy. Start the console again."),
            (b"unable to bind", "The private RPC port was busy. Start the console again."),
            (b"unable to start http", "Core could not start its local RPC listener."),
            (b"disk space", "Check the free space on the temporary drive."),
            (b"permission denied", "Check write access to the temporary folder."),
            (b"access is denied", "Check write access to the temporary folder."),
            (b"failed to write cookie", "Core could not write the temporary cookie."),
            (b"invalid parameter", "Check that the installed bitcoind is Core 29."),
            (b"error parsing", "Core could not read the isolated launch settings."),
        ):
            if needle in log:
                hint = message
                break
    return f"N01 Temporary Bitcoin Core exited during startup (exit {code}). {hint}"


def _ready(proc, folder, port):
    deadline = time.monotonic() + _START_SECONDS
    notice = time.monotonic() + 5
    reason = "N03 Waiting for the temporary Core listener."
    while True:
        code = proc.poll()
        if code is not None:
            raise ValueError(_exit_reason(folder, code))
        now = time.monotonic()
        if now >= deadline:
            raise ValueError(f"{reason} Startup timed out after {_START_SECONDS} seconds.")
        if now >= notice:
            print(f"Still starting Preview. {reason}", flush=True)
            notice = now + 10
        try:
            auth = _authorization(folder / "regtest" / ".cookie")
            chain = _rpc(port, auth, "getblockchaininfo", timeout=min(3, deadline - now))
            require(isinstance(chain, dict) and chain.get("chain") == "regtest" and
                    chain.get("blocks") == 0 and chain.get("bestblockhash") == GENESIS,
                    "N09 Expected a fresh isolated chain. No transactions submitted.")
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise _Starting("N03 Slow local connection.")
            network = _rpc(port, auth, "getnetworkinfo", timeout=min(3, remaining))
            require(isinstance(network, dict) and network.get("networkactive") is False and
                    network.get("connections") == 0 and type(network.get("version")) is int and
                    290000 <= network["version"] < 300000,
                    "N09 Expected offline Bitcoin Core 29 with zero peers.")
            return auth
        except _Starting as exc:
            reason = str(exc)
        except (OSError, http.client.HTTPException) as exc:
            number = getattr(exc, "winerror", None) or getattr(exc, "errno", None)
            suffix = f" (OS {number})" if number is not None else ""
            reason = f"N03 Waiting for the temporary Core listener{suffix}."
        time.sleep(min(.2, max(0, deadline - time.monotonic())))


@contextmanager
def node(bin_dir):
    daemon = bin_dir / ("bitcoind.exe" if os.name == "nt" else "bitcoind")
    require(daemon.is_file(), "N00 Bitcoin Core daemon missing.")
    with tempfile.TemporaryDirectory(prefix="CoinSnug1111-") as tmp:
        folder = Path(tmp).resolve()
        # Keep Core's default cookie and blank configuration entirely inside
        # this new data directory, including on Windows.
        (folder / "bitcoin.conf").touch(exist_ok=False)
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.bind((_HOST, 0))
            port = sock.getsockname()[1]
        common = ["-regtest", f"-datadir={folder}", f"-rpcport={port}"]
        result = subprocess.run(
            [daemon, *common, "-version"], cwd=folder, timeout=15, check=False,
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        require(result.returncode == 0 and b" version v29." in result.stdout.partition(b"\n")[0],
                "N00 Expected Bitcoin Core 29.")
        with (folder / "startup.log").open("wb") as errors:
            proc = subprocess.Popen(
                [daemon, *common, "-server=1", "-rpcbind=127.0.0.1", "-rpcallowip=127.0.0.1/32",
                 "-disablewallet", "-networkactive=0", "-connect=0", "-listen=0",
                 "-dnsseed=0", "-fixedseeds=0", "-dns=0", "-discover=0", "-listenonion=0",
                 "-persistmempool=0", "-printtoconsole=0"],
                cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=errors)
        auth = None
        try:
            auth = _ready(proc, folder, port)

            def rpc(method, *params):
                require(proc.poll() is None, "N11 Temporary node stopped.")
                try:
                    value = _rpc(port, auth, method, params)
                except (OSError, http.client.HTTPException):
                    raise ValueError(f"N11 Lost local connection during {method}.") from None
                # Preserve the original helper API. Exact decimal amounts are
                # passed as decimal text to satoshis(), never as binary floats.
                if value is None:
                    return ""
                return value if isinstance(value, str) else json.dumps(value, default=str)

            yield rpc
        finally:
            # Stop by RPC only once verified. Otherwise only touch our child.
            if proc.poll() is None:
                if auth is not None:
                    try:
                        _rpc(port, auth, "stop", timeout=3)
                    except (OSError, ValueError, http.client.HTTPException):
                        pass
                else:
                    proc.terminate()
                try:
                    proc.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()



def satoshis(amount):
    value = Decimal(amount) * 100_000_000
    require(value == value.to_integral_value(), "Fractional satoshi")
    return int(value)



"""CoinSnug 12.5.3 Android source checks. Optional --sdk checks the active Flutter installation."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PIN = dict(frameworkVersion="3.50.4", frameworkRevision="fd84ba6db81a704a5cc59ea539c3ecc244c930b3",
           engineRevision="9cd60c2018612c4602571f959abc20236181c996", dartSdkVersion="3.14.4")
WRAPPER = "497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7"
DIST = "553c78f50dafcd54d65b9a444649057857469edf836431389695608536d6b746"

def need(value, message):
    if not value:
        raise ValueError(message)

def sdk(binary):
    need(binary, "Flutter 3.50.4 is required.")
    output = subprocess.check_output([str(binary), "--no-version-check", "--version", "--machine"],
                                     cwd=ROOT, encoding="utf-8", errors="replace")
    for offset in re.finditer(r"{", output):
        try:
            data, _ = json.JSONDecoder().raw_decode(output[offset.start():])
        except ValueError:
            continue
        if isinstance(data, dict) and "frameworkRevision" in data:
            need(all(data.get(k) == v for k, v in PIN.items()), "Wrong Flutter framework, engine or Dart version.")
            return
    raise ValueError("Cannot verify the Flutter installation.")

def check():
    def contents(relative):
        return (ROOT / relative).read_text("utf-8")
    pub = contents("pubspec.yaml")
    for value in ("version: 1.0.49+52", "  sdk: '>=3.14.4 <4.0.0'", "  flutter: '>=3.50.4'"):
        need(value in pub.splitlines(), "Incorrect SDK constraint or app build")
    need(hashlib.sha256(contents("pubspec.lock").encode()).hexdigest() ==
         "1bc79e03c9e5a5cec6c7802afe68110ff97fc61094fe815625bc4353ea93d954", "Unexpected Dart dependency lock")
    main = contents("lib/main.dart")
    need("const String appVersion = '1.0.49';" in main, "App label mismatch")
    for name in ("lib/live.dart", "lib/bitcoin_reader.dart"):
        need(".followRedirects = false;" in contents(name), "Check redirect policy in " + name)
    for source in (ROOT / "lib").rglob("*.dart"):
        need(not re.search(r'badCertificateCallback|HttpOverrides|setTrustedCertificates|SecurityContext\(',
                           source.read_text("utf-8")), "Review trust override in " + source.name)
    base = "android/app/src/main/"
    app = ET.fromstring(contents(base+"AndroidManifest.xml")).find("application")
    android = "{http://schemas.android.com/apk/res/android}"
    for k, v in dict(usesCleartextTraffic="false", allowBackup="false",
                     networkSecurityConfig="@xml/network_security_config").items():
        need(app is not None and app.get(android+k) == v, "Incorrect manifest " + k)
    config = ET.fromstring(contents(base+"res/xml/network_security_config.xml"))
    need([x.tag for x in config] == ["base-config"] and config[0].get("cleartextTrafficPermitted") == "false"
         and [x.attrib for x in config.iter("certificates")] == [{"src":"system"}], "Incorrect TLS policy")
    gradle = contents("android/app/build.gradle.kts")
    for value in ('applicationId = "com.coinsnug.wallet.bitcoin"', 'minSdk = 30', 'isDebuggable = false',
                  'com.google.android.play:app-update:2.1.0', 'COINSNUG_LOCAL_REVIEW=true',
                  '"COINSNUG_LOCAL_REVIEW", localReview.toString()', 'assembleRelease'):
        need(value in gradle, "Check Android build configuration for " + value)
    wrapper = ROOT / "android/gradle/wrapper/gradle-wrapper.jar"
    if wrapper.exists():
        need(hashlib.sha256(wrapper.read_bytes()).hexdigest() == WRAPPER, "Unexpected Gradle bootstrap")
    props = contents("android/gradle/wrapper/gradle-wrapper.properties")
    need('distributionSha256Sum='+DIST in props.splitlines()
         and r'distributionUrl=https\://services.gradle.org/distributions/gradle-9.5.0-bin.zip' in props.splitlines(),
         "Unexpected Gradle distribution")
    need(len(list((ROOT / "test").glob("*_test.dart"))) == 66, "Incomplete test tree")
    print("Android source checks passed for CoinSnug 1.0.49 (52).")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sdk", action="store_true")
    args = parser.parse_args()
    check()
    if args.sdk:
        sdk(shutil.which("flutter"))
        print("Verified Flutter 3.50.4, its engine revision and Dart 3.14.4.")

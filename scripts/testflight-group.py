#!/usr/bin/env python3
"""Hands an uploaded build to a TestFlight group, once App Store Connect has processed it.

A group's automatic distribution takes only builds uploaded from Xcode's own Organizer, not
one uploaded by xcodebuild on a runner (the owner's groups, 2026-12-08), so the pipeline adds
its build to the group itself, through the App Store Connect API, with the key that uploaded it.

    needs: ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 MUXWAY_BUNDLE_ID BUILD_NUMBER MARKETING_VERSION
    may:   TESTFLIGHT_GROUP (default testers; matched without regard to case), TESTFLIGHT_WAIT (seconds, default 2400)

Python's standard library and the system's openssl only: the token is an ES256 JWT signed by
`openssl dgst`, its DER signature turned into the JWT's raw r||s. The key goes to a private
temporary file and is deleted at once. Nothing secret is printed: the API's errors are shown
by status and code, never with the request's headers.
"""
import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1/"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der: bytes) -> bytes:
    """ECDSA's DER signature (SEQUENCE of two INTEGERs) as JWT's 64 bytes, r then s."""
    if len(der) < 8 or der[0] != 0x30:
        raise ValueError("not a DER signature")
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("not a DER integer")
        n = der[i + 1]
        value = der[i + 2:i + 2 + n].lstrip(b"\x00")
        if len(value) > 32:
            raise ValueError("integer too long for P-256")
        out += value.rjust(32, b"\x00")
        i += 2 + n
    return out


def key_pem() -> bytes:
    raw = os.environ["ASC_KEY_P8"]
    if "BEGIN PRIVATE KEY" in raw:
        return (raw.strip() + "\n").encode()
    return base64.b64decode(raw)


def token(pem: bytes) -> str:
    now = int(time.time())
    header = b64url(json.dumps({"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}).encode())
    claims = b64url(json.dumps({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900,
                                "aud": "appstoreconnect-v1"}).encode())
    signing = f"{header}.{claims}".encode()
    with tempfile.NamedTemporaryFile(prefix="asc-", suffix=".p8", delete=False) as f:
        os.chmod(f.name, 0o600)
        f.write(pem)
        path = f.name
    try:
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", path], input=signing,
                             capture_output=True, check=True).stdout
    finally:
        os.remove(path)
    return f"{header}.{claims}.{b64url(der_to_raw(der))}"


class ApiError(Exception):
    pass


def call(pem: bytes, method: str, path: str, query=None, body=None):
    url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token(pem))
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            text = r.read()
            return json.loads(text) if text else {}
    except urllib.error.HTTPError as e:
        codes = []
        try:
            codes = [f"{x.get('code')}: {x.get('title')}" for x in json.loads(e.read()).get("errors", [])]
        except Exception:
            pass
        raise ApiError(f"{method} {path} answered {e.code} {'; '.join(codes)}") from None


def main() -> int:
    for v in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_P8", "MUXWAY_BUNDLE_ID", "BUILD_NUMBER", "MARKETING_VERSION"):
        if not os.environ.get(v):
            print(f"{v} is not set", file=sys.stderr)
            return 2
    group_name = os.environ.get("TESTFLIGHT_GROUP") or "testers"
    number, version = os.environ["BUILD_NUMBER"], os.environ["MARKETING_VERSION"]
    deadline = time.time() + int(os.environ.get("TESTFLIGHT_WAIT") or 2400)
    pem = key_pem()

    apps = call(pem, "GET", "apps", {"filter[bundleId]": os.environ["MUXWAY_BUNDLE_ID"], "limit": "1"})["data"]
    if not apps:
        print("no app in App Store Connect has the identifier", file=sys.stderr)
        return 1
    app = apps[0]["id"]

    groups = call(pem, "GET", "betaGroups", {"filter[app]": app, "limit": "200"})["data"]
    group = next((g for g in groups if (g["attributes"].get("name") or "").lower() == group_name.lower()), None)
    if group is None:
        print(f"no TestFlight group named {group_name!r}: make one, or set the variable TESTFLIGHT_GROUP", file=sys.stderr)
        return 1

    # The build shows in the API a while after the upload, then processes.
    state = "not listed yet"
    while True:
        builds = call(pem, "GET", "builds", {"filter[app]": app, "filter[version]": number,
                                             "filter[preReleaseVersion.version]": version, "limit": "1"})["data"]
        if builds:
            build = builds[0]
            state = build["attributes"].get("processingState", "")
            if state == "VALID":
                break
            if state in ("FAILED", "INVALID"):
                print(f"build {version} ({number}) did not process: {state}", file=sys.stderr)
                return 1
        if time.time() > deadline:
            print(f"build {version} ({number}) still {state} when the wait ran out", file=sys.stderr)
            return 1
        print(f"build {version} ({number}): {state or 'listed'}, waiting")
        time.sleep(30)

    # Apple has answered 404 NOT_FOUND to this request a moment after the build turned VALID
    # (build 0.1.1 (12), 2026-12-09): the build is not addressable there at once. Ask again for a
    # few minutes before giving up, and say what the group is when it never takes the build.
    attrs = group.get("attributes") or {}
    tries = int(os.environ.get("TESTFLIGHT_ADD_TRIES") or 40)
    for attempt in range(1, tries + 1):
        try:
            call(pem, "POST", f"betaGroups/{group['id']}/relationships/builds",
                 body={"data": [{"type": "builds", "id": build["id"]}]})
            break
        except ApiError as e:
            if attempt == tries:
                print(f"build {version} ({number}) is processed, but the group {group_name!r} "
                      f"(internal: {attrs.get('isInternalGroup')}, every build: {attrs.get('hasAccessToAllBuilds')}) "
                      f"did not take it after {tries} tries: {e}", file=sys.stderr)
                return 1
            print(f"build {version} ({number}): the group did not take it yet ({e}), asking again")
            time.sleep(30)
    print(f"build {version} ({number}) is in the TestFlight group {group_name!r}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ApiError as e:
        print(e, file=sys.stderr)
        sys.exit(1)

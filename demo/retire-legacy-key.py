"""Revoke the exact bootstrap credential, then verify it no longer authenticates."""

import json
import os
import urllib.error
import urllib.request

base = os.environ["API_URL"].rstrip("/") + "/api/v1"
key = os.environ["BOOTSTRAP_API_KEY"]
parts = key.split("_", 2)
if len(parts) != 3 or parts[0] != "cellar" or len(parts[1]) != 8:
    raise RuntimeError("The configured legacy credential has an invalid shape")


def request(method, path):
    req = urllib.request.Request(base + path, method=method, headers={"X-API-Key": key})
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        status = error.code
        error.close()
        return status, b""


status, body = request("GET", "/api-keys")
if status != 200:
    raise RuntimeError("Cannot verify the legacy credential before retirement")
matches = [entry for entry in json.loads(body) if entry["prefix"] == parts[1]]
if len(matches) != 1:
    raise RuntimeError("The exact legacy credential could not be identified")
entry = matches[0]
if entry["name"] != "bootstrap" or entry["scope"] != "admin" or entry["domain_ids"]:
    raise RuntimeError("The matched credential is not the expected platform bootstrap key")
status, _ = request("DELETE", "/api-keys/" + entry["id"])
if status != 204:
    raise RuntimeError("The exact legacy credential was not retired")
status, _ = request("GET", "/domains?limit=1")
if status != 401:
    raise RuntimeError("The retired credential unexpectedly still authenticates")
print(json.dumps({"retired_bootstrap_keys": 1, "old_credential_status": status}))

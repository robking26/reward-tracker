#!/usr/bin/env python3
"""App Store Connect chores for the TestFlight deploy, using the API key from GitHub Secrets.

  register-ids   Registers the app's bundle IDs (so the app can be created in App Store Connect) and
                 prints the team ID they belong to.
  check-app      Fails with a clear message if the app hasn't been created in App Store Connect yet.
  setup-testers  Makes an internal TestFlight group that gets every build automatically and adds the
                 account's App Store Connect users to it.

Reads ASC_KEY_ID, ASC_ISSUER_ID and KEY_PATH from the environment. Never prints personal details:
GitHub Actions logs on a public repository are public.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # PyJWT with cryptography

API = "https://api.appstoreconnect.apple.com/v1"
APP_ID = "com.robking.FitnessVault"
BUNDLE_IDS = [
    (APP_ID, "75 Hard"),
    (APP_ID + ".Widget", "75 Hard Widget"),
    (APP_ID + ".watchkitapp", "75 Hard Watch"),
]
GROUP = "Me"


def token():
    with open(os.environ["KEY_PATH"]) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, body=None, query=None):
    """Retries Apple's occasional server errors (5xx) a few times before giving up."""
    for attempt in range(4):
        status, result = _call(method, path, body, query)
        if status < 500:
            return status, result
        time.sleep(5 * (attempt + 1))
    return status, result


def _call(method, path, body=None, query=None):
    url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, {"errors": [{"detail": raw.decode(errors="replace")[:300]}]}


def errors(body):
    return "; ".join(e.get("detail") or e.get("title", "") for e in body.get("errors", [])) or "no detail"


def register_ids():
    team = None
    for identifier, name in BUNDLE_IDS:
        status, body = call("GET", "/bundleIds", query={"filter[identifier]": identifier, "limit": 200})
        if status >= 500:
            # Apple's side. Xcode registers the IDs itself while signing, so carry on without this.
            print(f"::warning::App Store Connect had a server error reading bundle IDs ({status}); continuing.")
            return
        if status != 200:
            sys.exit(f"Couldn't read bundle IDs ({status}): {errors(body)}. Is the key's access Admin?")
        match = next((d for d in body["data"] if d["attributes"]["identifier"] == identifier), None)
        if match is None:
            status, body = call("POST", "/bundleIds", {"data": {"type": "bundleIds", "attributes": {
                "identifier": identifier, "name": name, "platform": "IOS"}}})
            if status != 201:
                sys.exit(f"Couldn't register {identifier} ({status}): {errors(body)}")
            match = body["data"]
            print(f"Registered {identifier}")
        else:
            print(f"{identifier} already registered")
        team = team or match["attributes"].get("seedId")
    if team:
        print(f"Team ID: {team}")
        out = os.environ.get("GITHUB_OUTPUT")
        if out:
            with open(out, "a") as f:
                f.write(f"team={team}\n")


def check_app():
    status, body = call("GET", "/apps", query={"filter[bundleId]": APP_ID})
    if status != 200:
        sys.exit(f"::error::App Store Connect refused the request ({status}): {errors(body)}. "
                 "Check App Store Connect → Business for an agreement waiting to be accepted.")
    if not [a for a in body.get("data", []) if a["attributes"]["bundleId"] == APP_ID]:
        sys.exit(f"::error::There's no app with bundle ID {APP_ID} in App Store Connect yet. "
                 "Create it (Apps → + → New App), then run the deploy again.")
    print(f"App record for {APP_ID} found")


def setup_testers():
    status, body = call("GET", "/apps", query={"filter[bundleId]": APP_ID})
    apps = [a for a in body.get("data", []) if a["attributes"]["bundleId"] == APP_ID]
    if status != 200 or not apps:
        print(f"::warning::No app with bundle ID {APP_ID} in App Store Connect yet. Create it (docs/DEPLOY_FROM_PHONE.md, step 4).")
        return
    app = apps[0]["id"]
    status, body = call("GET", "/betaGroups", query={"filter[app]": app, "filter[name]": GROUP})
    group = next((g["id"] for g in body.get("data", []) if g["attributes"]["name"] == GROUP), None)
    if group is None:
        status, body = call("POST", "/betaGroups", {"data": {"type": "betaGroups",
            "attributes": {"name": GROUP, "isInternalGroup": True, "hasAccessToAllBuilds": True},
            "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
        if status != 201:
            print(f"::warning::Couldn't create the TestFlight group ({status}): {errors(body)}")
            return
        group = body["data"]["id"]
        print(f"Created the internal TestFlight group '{GROUP}' with every build available")
    else:
        print(f"TestFlight group '{GROUP}' already exists")

    status, body = call("GET", "/users", query={"limit": 50})
    if status != 200:
        print(f"::warning::Couldn't list App Store Connect users ({status}); add yourself to '{GROUP}' by hand.")
        return
    added = 0
    for user in body["data"]:
        a = user["attributes"]
        email = a.get("username")
        if not email:
            continue
        status, created = call("POST", "/betaTesters", {"data": {"type": "betaTesters",
            "attributes": {"email": email, "firstName": a.get("firstName") or "", "lastName": a.get("lastName") or ""},
            "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group}]}}}})
        if status == 201:
            added += 1
            continue
        # Already a tester: add the existing record to the group.
        status, found = call("GET", "/betaTesters", query={"filter[email]": email})
        for tester in found.get("data", []):
            s, _ = call("POST", f"/betaGroups/{group}/relationships/betaTesters",
                        {"data": [{"type": "betaTesters", "id": tester["id"]}]})
            if s in (204, 409):
                added += 1
    print(f"{added} tester(s) in '{GROUP}'. Accept the invite in the TestFlight app.")


if __name__ == "__main__":
    {"register-ids": register_ids, "check-app": check_app, "setup-testers": setup_testers}[sys.argv[1]]()

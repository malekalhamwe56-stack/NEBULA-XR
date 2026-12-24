"""Finds one app in App Store Connect by its name and prints what an upload over it needs.

Usage: find_app.py <name> <key file> <key id> <issuer id>   (reads only; changes nothing)
Writes TARGET_BUNDLE and TARGET_VERSION to $GITHUB_ENV. Stops unless exactly one app has that name.
"""
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

import jwt

name, key_file, key_id, issuer = sys.argv[1:5]
now = int(time.time())
token = jwt.encode({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"},
                   open(key_file).read(), algorithm="ES256", headers={"kid": key_id})


def get(path, **query):
    url = "https://api.appstoreconnect.apple.com/v1/" + path + "?" + urllib.parse.urlencode(query)
    request = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    return json.load(urllib.request.urlopen(request, timeout=60))


def plain(text):
    return re.sub(r"[^a-z0-9]", "", text.lower())


apps = get("apps", limit=200, **{"fields[apps]": "name,bundleId"})["data"]
found = [a for a in apps if plain(a["attributes"]["name"]) == plain(name)]
if len(found) != 1:
    near = [a["attributes"]["name"] for a in apps if "cinema" in plain(a["attributes"]["name"])]
    print(f"::error::{len(found)} apps are named {name}. Close names: {near}. Nothing was uploaded.")
    sys.exit(1)
app = found[0]
bundle = app["attributes"]["bundleId"]


def number(text):
    return tuple(int(part) for part in re.findall(r"\d+", text)[:3])


versions = [v["attributes"]["version"] for v in get("preReleaseVersions", limit=200, **{"filter[app]": app["id"]})["data"]]
store = get(f"apps/{app['id']}/appStoreVersions", limit=50)["data"]
versions += [v["attributes"]["versionString"] for v in store]
live = [v["attributes"]["versionString"] for v in store if v["attributes"].get("appStoreState") == "READY_FOR_SALE"]
highest = max((number(v) for v in versions if number(v)), default=(0,))
highest += (0,) * (2 - len(highest))
target = f"{highest[0]}.{highest[1] + 1}"   # above every earlier version, so Apple accepts the build
print(f"::notice::Uploading over {app['attributes']['name']} ({bundle}), highest version so far "
      f"{'.'.join(map(str, highest))}, new version {target}, on the public App Store: {'yes' if live else 'no'}")
with open(os.environ["GITHUB_ENV"], "a") as out:
    out.write(f"TARGET_BUNDLE={bundle}\nTARGET_VERSION={target}\n")

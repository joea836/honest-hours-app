"""Fill in the Honest Hours App Store listing through the App Store Connect API.

Run by the "Store listing" workflow. Reads the API key from environment variables
(ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8). Safe to run again: it updates what is there.
With SUBMIT=yes it also sends the version to App Review (manual release afterwards).
Nothing here makes the app go live: releasing stays a separate, manual step.
"""
import glob
import hashlib
import json
import os
import sys
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "uk.co.strawberryworks.honesthours"
HERE = os.path.dirname(os.path.abspath(__file__))
SHOTS = sorted(glob.glob(os.path.join(HERE, "..", "app-store", "screenshots-uk", "*.png")))
TERRITORIES = ["GBR", "USA", "CAN", "AUS", "NZL"]

URLS = {
    "support": "https://strawberryworks.co.uk/honest-hours/support/",
    "marketing": "https://strawberryworks.co.uk/honest-hours/",
    "privacy": "https://strawberryworks.co.uk/honest-hours/privacy/",
}

NAME = os.environ.get("APP_NAME") or None  # None: keep the name Joe chose when he created the app
SUBTITLE = "Overtime, Wage & Shift Tracker"

DESC_UK = """You worked the hours. Honest Hours makes sure they add up.

Clock in with one tap when your shift starts and clock out when it ends. Honest Hours counts your time, takes off your unpaid breaks and shows what you've earned, to the penny, while you work.

Made for shift work:
• Night shifts that run past midnight are counted properly
• Overtime worked out for you, by the week or by the day, at time and a half or any rate you set
• Unpaid breaks taken off automatically
• Totals for the week, your pay period or any dates you choose, so you can check your payslip
• Forgot to clock in? Add or fix a shift in seconds
• A reminder if you forget to clock out
• Several jobs, each with its own rate, and all your jobs added together
• Clock in and out from a Home Screen widget or with Siri
• Pay in pounds, dollars, euros and more
• Dark for nights and a bright version for days

Send a timesheet that adds up. Share a clean PDF or a spreadsheet with your manager, with every shift, break and total shown.

Honest about your data:
• No account and no sign-up
• No adverts and no tracking
• Your hours stay on your phone
• Back up your hours to a file and put them back any time

Free to use, with every feature included.

Pay shown is an estimate before tax. Overtime rules depend on your contract and local law.

Questions or something not adding up? Email hello@strawberryworks.co.uk. A real person replies."""

DESC_US = (DESC_UK.replace("payslip", "paycheck").replace("a timesheet", "a time card")
           .replace("adverts", "ads"))

PROMO_UK = ("Clock in with one tap and watch your pay add up. Night shifts, breaks and overtime "
            "worked out for you. No account, no adverts, and your hours never leave your phone.")
PROMO_US = PROMO_UK.replace("adverts", "ads")

KEYWORDS_UK = "timesheet,time,clock,work,log,hourly,payslip,rota,nurse,night,salary,earnings,break,job,week,rate"
KEYWORDS_US = "timesheet,time,clock,work,log,hourly,paycheck,tips,nurse,night,salary,earnings,break,job,card,rate"

REVIEW_NOTES = (
    "Honest Hours is an hours and pay calculator for people paid by the hour. It needs no account "
    "and makes no network calls. To try it: enter an hourly rate, tap Clock in, wait a minute, then "
    "tap Clock out and open Timesheet to see the week. Settings lets you change the pay rate, "
    "overtime rules, currency and the light or dark look. Pay figures are estimates before tax, and "
    "the app says so. Everything in the app is free; there are no purchases."
)

LOCALES = {
    "en-GB": dict(description=DESC_UK, keywords=KEYWORDS_UK, promotionalText=PROMO_UK),
    "en-US": dict(description=DESC_US, keywords=KEYWORDS_US, promotionalText=PROMO_US),
}

problems = []


def token():
    key = os.environ["ASC_KEY_P8"]
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
        key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


S = requests.Session()


def private_contact():
    """Reviewer contact details, kept out of this public repo in plain text.

    app-store/review-contact.enc.json is encrypted to the public half of the App Store Connect
    key (ECDH P-256 + HKDF-SHA256 + AES-GCM), so only this workflow, which holds the secret key,
    can read it."""
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF
    priv = serialization.load_pem_private_key(os.environ["ASC_KEY_P8"].encode(), password=None)
    print("  public key for encrypting contact details:")
    print(priv.public_key().public_bytes(serialization.Encoding.PEM,
          serialization.PublicFormat.SubjectPublicKeyInfo).decode())
    path = os.path.join(os.path.dirname(__file__), "..", "app-store", "review-contact.enc.json")
    if not os.path.exists(path):
        return {}
    blob = json.load(open(path))
    eph = serialization.load_pem_public_key(blob["eph"].encode())
    shared = priv.exchange(ec.ECDH(), eph)
    key = HKDF(algorithm=hashes.SHA256(), length=32, salt=None, info=b"honest-hours-contact").derive(shared)
    import base64
    data = json.loads(AESGCM(key).decrypt(base64.b64decode(blob["nonce"]), base64.b64decode(blob["ct"]), None))
    for v in data.values():
        print("::add-mask::" + v)
    return data


def call(method, path, body=None, ok=(200, 201, 204), soft=False):
    S.headers["Authorization"] = "Bearer " + token()
    r = S.request(method, API + path, json=body, timeout=60)
    if r.status_code not in ok:
        msg = f"{method} {path} -> {r.status_code}: {r.text[:800]}"
        if soft:
            problems.append(msg)
            print("  ! " + msg)
            return None
        sys.exit("FAILED " + msg)
    return r.json() if r.text else {}


def step(text):
    print("\n== " + text, flush=True)


# ---------------------------------------------------------------- the app
step("Find the app")
apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
if not apps:
    sys.exit("NO_APP_RECORD: create the app in App Store Connect first (bundle id " + BUNDLE_ID + ")")
app = apps[0]
APP_ID = app["id"]
print("app", APP_ID, app["attributes"].get("name"), "primary locale", app["attributes"].get("primaryLocale"))

call("PATCH", f"/v1/apps/{APP_ID}", {"data": {"type": "apps", "id": APP_ID, "attributes": {
    "contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}}, soft=True)

# ---------------------------------------------------------------- app info: name, subtitle, privacy, categories
step("App information")
infos = call("GET", f"/v1/apps/{APP_ID}/appInfos")["data"]
info = next((i for i in infos if i["attributes"].get("appStoreState") not in ("READY_FOR_SALE",)), infos[0])
INFO_ID = info["id"]
call("PATCH", f"/v1/appInfos/{INFO_ID}", {"data": {"type": "appInfos", "id": INFO_ID, "relationships": {
    "primaryCategory": {"data": {"type": "appCategories", "id": "BUSINESS"}},
    "secondaryCategory": {"data": {"type": "appCategories", "id": "FINANCE"}},
}}}, soft=True)
info_locs = {l["attributes"]["locale"]: l for l in call("GET", f"/v1/appInfos/{INFO_ID}/appInfoLocalizations")["data"]}
chosen = NAME or app["attributes"].get("name")
print("  name:", chosen)
for loc in LOCALES:
    attrs = {"name": chosen, "subtitle": SUBTITLE, "privacyPolicyUrl": URLS["privacy"]}
    if loc in info_locs:
        call("PATCH", f"/v1/appInfoLocalizations/{info_locs[loc]['id']}", {"data": {
            "type": "appInfoLocalizations", "id": info_locs[loc]["id"], "attributes": attrs}}, soft=True)
    else:
        call("POST", "/v1/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
             "attributes": dict(attrs, locale=loc),
             "relationships": {"appInfo": {"data": {"type": "appInfos", "id": INFO_ID}}}}}, soft=True)
    print("  info", loc, "done")

# ---------------------------------------------------------------- age rating (4+)
step("Age rating")
age = call("GET", f"/v1/appInfos/{INFO_ID}/ageRatingDeclaration", soft=True)
if age and age.get("data"):
    current = age["data"]["attributes"]
    attrs = {}
    for k, v in current.items():
        if isinstance(v, bool):
            attrs[k] = False
        elif isinstance(v, str) and v in ("NONE", "INFREQUENT_OR_MILD", "FREQUENT_OR_INTENSE",
                                         "INFREQUENT", "FREQUENT_OR_INTENSE"):
            attrs[k] = "NONE"
        elif v is None and k not in ("kidsAgeBand", "ageRatingOverride", "ageRatingOverrideV2",
                                     "koreaAgeRatingOverride", "developerAgeRatingInfoUrl"):
            attrs[k] = None
    # Unset fields: fill the known ones explicitly.
    for k in ("alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated",
              "horrorOrFearThemes", "matureOrSuggestiveThemes", "medicalOrTreatmentInformation",
              "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
              "violenceCartoonOrFantasy", "violenceRealistic", "violenceRealisticProlongedGraphicOrSadistic",
              "gunsOrOtherWeapons"):
        if current.get(k) is None or k in attrs:
            attrs[k] = "NONE"
    for k in ("gambling", "unrestrictedWebAccess", "lootBox", "messagingAndChat", "parentalControls",
              "ageAssurance", "userGeneratedContent", "advertising", "healthOrWellnessTopics", "socialMedia"):
        if k in current or current.get(k) is None:
            attrs[k] = False
    attrs = {k: v for k, v in attrs.items() if v is not None
             and "Override" not in k and k not in ("kidsAgeBand", "developerAgeRatingInfoUrl")}
    r = call("PATCH", f"/v1/ageRatingDeclarations/{age['data']['id']}", {"data": {
        "type": "ageRatingDeclarations", "id": age["data"]["id"], "attributes": attrs}}, soft=True)
    if r is None:
        # Retry with only the fields Apple already lists, in case a guessed field name was refused.
        attrs = {k: v for k, v in attrs.items() if k in current}
        call("PATCH", f"/v1/ageRatingDeclarations/{age['data']['id']}", {"data": {
            "type": "ageRatingDeclarations", "id": age["data"]["id"], "attributes": attrs}}, soft=True)
    print("  age rating sent")

# ---------------------------------------------------------------- price: free, and where it is sold
step("Price (free)")
sched = call("GET", f"/v1/apps/{APP_ID}/appPriceSchedule", soft=True, ok=(200,))
pts = call("GET", f"/v1/apps/{APP_ID}/appPricePoints?filter[territory]=GBR&limit=200", soft=True)
free = None
if pts:
    free = next((p for p in pts["data"] if float(p["attributes"]["customerPrice"]) == 0.0), None)
if free:
    call("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": {"data": {"type": "apps", "id": APP_ID}},
            "baseTerritory": {"data": {"type": "territories", "id": "GBR"}},
            "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
        "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": free["id"]}}}}],
    }, soft=True)
    print("  free in GBR, the other countries follow it")
else:
    problems.append("Could not find the free price point")

step("Countries")
avail = call("GET", f"/v1/apps/{APP_ID}/appAvailabilityV2", soft=True, ok=(200, 404))
if avail and avail.get("data"):
    # Already set up: switch each country on or off one by one.
    av_id = avail["data"]["id"]
    url = f"/v2/appAvailabilities/{av_id}/territoryAvailabilities?limit=200&include=territory"
    changed = 0
    while url:
        page = call("GET", url, soft=True)
        if not page:
            break
        for ta in page["data"]:
            terr = ta["relationships"]["territory"]["data"]["id"]
            want = terr in TERRITORIES
            if ta["attributes"].get("available") != want:
                call("PATCH", f"/v1/territoryAvailabilities/{ta['id']}", {"data": {
                    "type": "territoryAvailabilities", "id": ta["id"],
                    "attributes": {"available": want}}}, soft=True)
                changed += 1
        nxt = page.get("links", {}).get("next")
        url = nxt.replace("https://api.appstoreconnect.apple.com", "") if nxt else None
    print("  updated", changed, "countries")
else:
    # First time: Apple wants every country listed, on or off.
    all_t, url = [], "/v1/territories?limit=200"
    while url:
        page = call("GET", url)
        all_t += [t["id"] for t in page["data"]]
        nxt = page.get("links", {}).get("next")
        url = nxt.replace("https://api.appstoreconnect.apple.com", "") if nxt else None
    call("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": False},
                 "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}},
                                   "territoryAvailabilities": {"data": [
                                       {"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in all_t]}}},
        "included": [{"type": "territoryAvailabilities", "id": f"${{{t}}}",
                      "attributes": {"available": t in TERRITORIES},
                      "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in all_t],
    }, soft=True)
    print("  set", len(all_t), "countries,", len(TERRITORIES), "switched on")

# ---------------------------------------------------------------- the version
step("Version 1.0")
vers = call("GET", f"/v1/apps/{APP_ID}/appStoreVersions?filter[platform]=IOS")["data"]
ver = next((v for v in vers if v["attributes"]["appStoreState"] in (
    "PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED")), None)
if not ver:
    print("  states:", [(v["attributes"]["versionString"], v["attributes"]["appStoreState"]) for v in vers])
    if vers:
        ver = vers[0]
    else:
        ver = call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
                   "attributes": {"platform": "IOS", "versionString": "1.0"},
                   "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
VER_ID = ver["id"]
print("  version", ver["attributes"]["versionString"], ver["attributes"]["appStoreState"])
call("PATCH", f"/v1/appStoreVersions/{VER_ID}", {"data": {"type": "appStoreVersions", "id": VER_ID, "attributes": {
    "copyright": "2026 Strawberry Works Limited", "releaseType": "MANUAL", "versionString": "1.0"}}}, soft=True)

ver_locs = {l["attributes"]["locale"]: l for l in call("GET", f"/v1/appStoreVersions/{VER_ID}/appStoreVersionLocalizations")["data"]}
for loc, text in LOCALES.items():
    attrs = dict(text, supportUrl=URLS["support"], marketingUrl=URLS["marketing"])
    if loc in ver_locs:
        call("PATCH", f"/v1/appStoreVersionLocalizations/{ver_locs[loc]['id']}", {"data": {
            "type": "appStoreVersionLocalizations", "id": ver_locs[loc]["id"], "attributes": attrs}}, soft=True)
    else:
        made = call("POST", "/v1/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                    "attributes": dict(attrs, locale=loc),
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": VER_ID}}}}}, soft=True)
        if made:
            ver_locs[loc] = made["data"]
    print("  text", loc, "done")

# ---------------------------------------------------------------- screenshots
step("Screenshots (6.9 inch iPhone)")
for loc, l in ver_locs.items():
    if loc not in LOCALES:
        continue
    sets = call("GET", f"/v1/appStoreVersionLocalizations/{l['id']}/appScreenshotSets")["data"]
    sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_IPHONE_67"), None)
    if sset:
        have = call("GET", f"/v1/appScreenshotSets/{sset['id']}/appScreenshots")["data"]
        if len(have) == len(SHOTS) and all(h["attributes"].get("assetDeliveryState", {}).get("state") == "COMPLETE" for h in have):
            print("  ", loc, "already has", len(have))
            continue
        for h in have:
            call("DELETE", f"/v1/appScreenshots/{h['id']}", soft=True)
    else:
        sset = call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                    "attributes": {"screenshotDisplayType": "APP_IPHONE_67"},
                    "relationships": {"appStoreVersionLocalization": {"data": {
                        "type": "appStoreVersionLocalizations", "id": l["id"]}}}}})["data"]
    for path in SHOTS:
        data = open(path, "rb").read()
        res = call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
                   "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
                   "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sset["id"]}}}}})["data"]
        for op in res["attributes"]["uploadOperations"]:
            part = data[op["offset"]: op["offset"] + op["length"]]
            hdrs = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            up = requests.request(op["method"], op["url"], data=part, headers=hdrs, timeout=120)
            up.raise_for_status()
        call("PATCH", f"/v1/appScreenshots/{res['id']}", {"data": {"type": "appScreenshots", "id": res["id"],
             "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
        print("  ", loc, os.path.basename(path), "uploaded")

# ---------------------------------------------------------------- notes for the reviewer
step("Notes for Apple's reviewer")
rd = call("GET", f"/v1/appStoreVersions/{VER_ID}/appStoreReviewDetail", soft=True, ok=(200,))
rattrs = {"notes": REVIEW_NOTES, "demoAccountRequired": False, "contactEmail": "hello@strawberryworks.co.uk",
          "contactFirstName": "Joe"}
rattrs.update(private_contact())
if rd and rd.get("data"):
    call("PATCH", f"/v1/appStoreReviewDetails/{rd['data']['id']}", {"data": {"type": "appStoreReviewDetails",
         "id": rd["data"]["id"], "attributes": rattrs}}, soft=True)
    missing = [k for k in ("contactLastName", "contactPhone")
               if not (rattrs.get(k) or rd["data"]["attributes"].get(k))]
else:
    call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": rattrs,
         "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": VER_ID}}}}}, soft=True)
    missing = [k for k in ("contactLastName", "contactPhone") if not rattrs.get(k)]
if missing:
    problems.append("Reviewer contact still needs: " + ", ".join(missing) + " (fill these in App Store Connect, App Review Information)")

# ---------------------------------------------------------------- the build
step("Attach the newest build")
builds = call("GET", f"/v1/builds?filter[app]={APP_ID}&sort=-uploadedDate&limit=5")["data"]
for b in builds:
    print("  build", b["attributes"]["version"], b["attributes"]["processingState"], b["attributes"].get("uploadedDate"))
ready = next((b for b in builds if b["attributes"]["processingState"] == "VALID"), None)
if ready:
    if b := ready:
        call("PATCH", f"/v1/builds/{b['id']}", {"data": {"type": "builds", "id": b["id"],
             "attributes": {"usesNonExemptEncryption": False}}}, soft=True)
    call("PATCH", f"/v1/appStoreVersions/{VER_ID}/relationships/build",
         {"data": {"type": "builds", "id": ready["id"]}}, soft=True)
    print("  attached build", ready["attributes"]["version"])
else:
    problems.append("No processed build yet: Apple is still processing the upload, or it has not been uploaded")

# ---------------------------------------------------------------- submit
if os.environ.get("SUBMIT") == "yes" and missing:
    step("Submit for review")
    print("  NOT SUBMITTED: reviewer contact is not saved yet")
elif os.environ.get("SUBMIT") == "yes":
    step("Submit for review")
    sub = call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
               "attributes": {"platform": "IOS"},
               "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]
    call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
         "relationships": {"reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
                           "appStoreVersion": {"data": {"type": "appStoreVersions", "id": VER_ID}}}}})
    call("PATCH", f"/v1/reviewSubmissions/{sub['id']}", {"data": {"type": "reviewSubmissions", "id": sub["id"],
         "attributes": {"submitted": True}}})
    print("  SUBMITTED for review")

step("Summary")
if problems:
    print("Still to sort out:")
    for p in problems:
        print(" - " + p)
else:
    print("Everything filled in.")

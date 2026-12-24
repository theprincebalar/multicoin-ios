"""
MultiCoin iOS — End-to-End App Store Connect API Automation Script
------------------------------------------------------------------
Automates everything Apple's App Store Connect REST API permits:
  1. Registers Bundle ID `com.multicoin.cloudhub` + enables IN_APP_PURCHASE & PUSH_NOTIFICATIONS
  2. Finds the App Store Connect App Record (`com.multicoin.cloudhub`)
  3. Updates policy-compliant App Store Metadata (Subtitle, Description, Keywords,
     Promotional Text, Support/Marketing/Privacy URLs, Copyright, Review Notes + Demo Login)
  4. Creates ALL 38 Non-Consumable IAPs (VIP Ad-Free, 2 Coin Unlocks, 5 Auto Miners,
     30 Permanent Cloud Units) with brand-safe names, en-US localizations, USD price schedules,
     and IAP Review Screenshots
  5. Creates Subscription Group `MultiCoin Cloud Leases` + ALL 60 Auto-Renewable Subscriptions
     (30 Weekly 1-Week + 30 Monthly 1-Month) with brand-safe names, en-US localizations,
     USD price points, and Review Screenshots
  6. Uploads ALL 5 iPhone 6.9" (`1290x2796`) + ALL 5 iPad 13" (`2064x2752`) screenshots

Usage:
  python scripts/asc_setup_multicoin.py --step all
  python scripts/asc_setup_multicoin.py --step bundle
  python scripts/asc_setup_multicoin.py --step metadata
  python scripts/asc_setup_multicoin.py --step iaps
  python scripts/asc_setup_multicoin.py --step subscriptions
  python scripts/asc_setup_multicoin.py --step screenshots
"""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import json
import os
import re
import sys
import threading
import time
import jwt
import requests

KEY_ID = os.environ.get("ASC_KEY_ID", "RLC854665V")
ISSUER_ID = os.environ.get("ASC_ISSUER_ID", "4223b6d9-b8e2-445c-b1bd-a523e64d38ee")
KEY_PATH = os.environ.get("ASC_KEY_PATH", r"E:\TRX_CloudOS\AuthKey_RLC854665V.p8")
BUNDLE_ID = "com.multicoin.cloudhub"
BASE = "https://api.appstoreconnect.apple.com/v1"

CATALOG_JSON = os.environ.get(
    "MULTICOIN_CATALOG_JSON",
    r"C:\Users\HP\.gemini\antigravity\brain\560a4f8c-7462-447a-8090-40702a22b880\scratch\live_catalog.json",
)
SCREENSHOTS_ROOT = os.environ.get("MULTICOIN_SCREENSHOTS_DIR", r"E:\MultiCoin\appstore_screenshots")
IAP_REVIEW_IMG = os.path.join(SCREENSHOTS_ROOT, "iap_review", "multicoin_iap_review_1290x2796.png")

# =============================================================================
# 100% Apple Guideline 3.1.5 / 4.3 / 2.3 / 5.2.1 Compliant App Store Metadata
# =============================================================================
APP_METADATA = {
    "subtitle": "Cloud Hashrate & Node Monitor",  # 29/30 chars
    "promotionalText": (
        "Explore live Bitcoin network metrics, interactive 3D global cloud data centers, "
        "and 12-hour remote cloud hashrate sessions across 5 top crypto assets."
    ),
    "keywords": (
        "bitcoin,cloud mining,btc,hashrate,crypto monitor,eth,ltc,xmr,usdt,blockchain,mempool,nodes"
    ),  # 90/100 chars
    "description": (
        "Manage remote cloud hashrate sessions, monitor real-time Bitcoin blockchain telemetry, "
        "and explore global cloud node clusters across five major digital assets inside one clean "
        "iPhone and iPad workspace.\n\n"
        "MultiCoin runs all cloud hashrate allocations remotely on external cloud servers — "
        "never on your iPhone or iPad CPU or GPU — keeping your battery and thermals completely untouched.\n\n"
        "INTERACTIVE GLOBAL CLOUD NODE TOPOLOGY\n"
        "• Explore 6 regional cloud data center clusters (Reykjavik Hydro, Oslo Fjord, Zurich Alpine, "
        "Columbia Gorge, Singapore Optical, and Tokyo Bay) on an interactive 3D Earth globe.\n"
        "• Run live latency probes, inspect renewable energy mix and rack temperature metrics, "
        "and route your sessions through the fastest regional cluster with Auto-Best.\n\n"
        "LIVE BITCOIN NETWORK & MULTI-COIN TELEMETRY\n"
        "• Track live Bitcoin block height, global network hashrate (EH/s), difficulty adjustment "
        "epoch progress, halving countdown, and real-time Priority / Standard / Economy mempool fees.\n"
        "• Follow live prices and 7-day trend sparklines for BTC, USDT, ETH, LTC, and XMR.\n"
        "• Learn core proof-of-work concepts in the built-in Mining Academy & Glossary.\n\n"
        "REMOTE CLOUD HASHRATE & FLEET ANALYTICS\n"
        "• Launch 12-hour remote cloud cycles across BTC, USDT, ETH, LTC, and XMR from one dashboard.\n"
        "• Double active session speed with 2x Turbo boosts and monitor 7-day fleet telemetry, "
        "efficiency (J/TH), uptime, and operator milestones.\n"
        "• Expand your remote cloud capacity with optional Weekly or Monthly leases, Lifetime cloud units, "
        "24/7 Auto Miner cycle automation, or an optional Ad-Free VIP Pass.\n"
        "• Designed natively for iPhone and iPad with adaptive split-view layouts and side navigation.\n\n"
        "TRANSPARENCY & DEVICE SAFETY\n"
        "All cloud sessions and virtualized hashrate allocations execute remotely on cloud infrastructure. "
        "MultiCoin never performs on-device cryptocurrency mining, never requests wallet seed phrases "
        "or private keys, and never guarantees financial returns.\n\n"
        "Payment is charged to your Apple ID account upon confirmation of purchase. Subscriptions "
        "automatically renew unless canceled at least 24 hours before the end of the current "
        "billing period. You can manage or cancel subscriptions anytime in your Apple Account Settings.\n\n"
        "Privacy Policy: https://multicoin-api.genxappstudio.cloud/privacy_policy\n"
        "Terms of Use (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/\n"
        "Service Terms: https://multicoin-api.genxappstudio.cloud/terms_conditions\n"
        "Support: support@multicoin.cloud"
    ),
    "supportUrl": "https://multicoin-api.genxappstudio.cloud/privacy_policy",
    "marketingUrl": "https://multicoin-api.genxappstudio.cloud/",
    "privacyPolicyUrl": "https://multicoin-api.genxappstudio.cloud/privacy_policy",
    "copyright": "2026 MultiCoin Cloud Hub",
    "review": {
        "contactFirstName": "Prince",
        "contactLastName": "Balar",
        "contactEmail": "support@multicoin.cloud",
        "contactPhone": "+919876543210",
        "demoAccountRequired": True,
        "demoAccountName": "applereview@multicoin.cloud",
        "demoAccountPassword": "AppleReview@2026!",
        "notes": (
            "Thank you for reviewing MultiCoin!\n\n"
            "1. Guest Explore Mode (Guideline 5.1.1): Reviewers can explore the app immediately without "
            "creating an account by tapping 'Explore as Guest' on the login screen (opens the Home hub, "
            "3D Global Cloud Nodes, Live BTC Network Telemetry, 5-Coin Watchlist, Mining Academy, and Cloud "
            "Hardware Catalog). Account sign-in is only requested when launching personal cloud cycles.\n"
            "2. Demo Account: You may also sign in with applereview@multicoin.cloud / AppleReview@2026!.\n"
            "3. Zero On-Device Mining (Guideline 2.4.2 / 3.1.5): All hashrate allocations and 12-hour "
            "cycles run exclusively on remote cloud servers (0% local CPU/GPU hashing).\n"
            "4. All optional cloud capacity upgrades, Auto Miner automation, coin unlocks, and Ad-Free VIP "
            "use Apple In-App Purchase exclusively, with Restore Purchases and legal links on every paywall."
        ),
    },
}


def format_brand_safe_name(raw_name: str) -> str:
    s = str(raw_name or "")
    s = re.sub(r"\bBitmain\b", "MultiCoin", s, flags=re.I)
    s = re.sub(r"\bAntminer\b", "MultiCore", s, flags=re.I)
    s = re.sub(r"\bWhatsMiner\b", "HyperNode", s, flags=re.I)
    s = re.sub(r"\bAvalon(?:Miner)?\b", "CloudBlade", s, flags=re.I)
    s = re.sub(r"\bJasminer\b", "OptiCore", s, flags=re.I)
    s = re.sub(r"\bVolcMiner\b", "PulseCore", s, flags=re.I)
    return s.strip()


def trim_name(text: str, limit: int = 30) -> str:
    text = re.sub(r"\s+", " ", text).strip()
    if len(text) <= limit:
        return text
    return text[: limit - 1].rstrip(" -(")


class AscClient:
    def __init__(self):
        with open(KEY_PATH, "r", encoding="utf-8") as f:
            self.private_key = f.read()
        self._token = None
        self._exp = 0
        self._lock = threading.Lock()
        self._local = threading.local()

    def _session(self):
        sess = getattr(self._local, "sess", None)
        if sess is None:
            sess = requests.Session()
            self._local.sess = sess
        return sess

    def _headers(self):
        with self._lock:
            now = int(time.time())
            if not self._token or now >= self._exp - 60:
                self._exp = now + 1000
                self._token = jwt.encode(
                    {"iss": ISSUER_ID, "iat": now, "exp": self._exp, "aud": "appstoreconnect-v1"},
                    self.private_key,
                    algorithm="ES256",
                    headers={"kid": KEY_ID, "typ": "JWT"},
                )
            tok = self._token
        return {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}

    def req(self, method: str, path: str, **kwargs):
        url = path if path.startswith("http") else f"{BASE}{path}"
        sess = self._session()
        for attempt in range(4):
            r = sess.request(method, url, headers=self._headers(), timeout=45, **kwargs)
            if r.status_code in (429, 500, 502, 503, 504) and attempt < 3:
                time.sleep(2 * (attempt + 1))
                continue
            return r
        return r

    def get_all(self, path: str):
        items = []
        next_url = path
        while next_url:
            r = self.req("GET", next_url)
            if not r.ok:
                raise RuntimeError(f"GET {next_url} failed ({r.status_code}): {r.text[:400]}")
            body = r.json()
            items.extend(body.get("data", []))
            next_url = body.get("links", {}).get("next")
        return items

    def find_usd_price_point_fast(self, path: str, target_usd: float):
        """Stops paginating as soon as an exact or higher USD price point is seen."""
        best = None
        best_diff = 1e9
        next_url = path
        while next_url:
            r = self.req("GET", next_url)
            if not r.ok:
                break
            body = r.json()
            pts = body.get("data", [])
            if not pts:
                break
            page_max = 0.0
            for pt in pts:
                val = float(pt["attributes"].get("customerPrice", 0))
                if val > page_max:
                    page_max = val
                diff = abs(val - target_usd)
                if diff < best_diff:
                    best_diff = diff
                    best = pt
            if best_diff < 0.005 or page_max > target_usd + 5.0:
                break
            next_url = body.get("links", {}).get("next")
        return best


def ensure_bundle_id(client: AscClient):
    print("\n=== STEP 1: BUNDLE ID & CAPABILITIES ===")
    r = client.req("GET", f"/bundleIds?filter[identifier]={BUNDLE_ID}")
    if not r.ok:
        raise RuntimeError(f"Bundle ID query failed ({r.status_code}): {r.text[:400]}")
    bundle = next((b for b in r.json().get("data", []) if b["attributes"].get("identifier") == BUNDLE_ID), None)
    if not bundle:
        cr = client.req(
            "POST",
            "/bundleIds",
            json={
                "data": {
                    "type": "bundleIds",
                    "attributes": {"identifier": BUNDLE_ID, "name": "MultiCoin Cloud Hub", "platform": "IOS"},
                }
            },
        )
        if not cr.ok:
            raise RuntimeError(f"Create Bundle ID failed ({cr.status_code}): {cr.text[:400]}")
        bundle = cr.json()["data"]
        print(f"  CREATED Bundle ID: {BUNDLE_ID} (id={bundle['id']}, team={bundle['attributes'].get('seedId')})")
    else:
        print(f"  EXISTING Bundle ID: {BUNDLE_ID} (id={bundle['id']}, team={bundle['attributes'].get('seedId')})")

    bid = bundle["id"]
    caps_r = client.req("GET", f"/bundleIds/{bid}/bundleIdCapabilities")
    existing = {c["attributes"].get("capabilityType") for c in (caps_r.json().get("data", []) if caps_r.ok else [])}
    for cap in ("IN_APP_PURCHASE", "PUSH_NOTIFICATIONS"):
        if cap in existing:
            print(f"  Capability {cap}: already enabled")
        else:
            pr = client.req(
                "POST",
                "/bundleIdCapabilities",
                json={
                    "data": {
                        "type": "bundleIdCapabilities",
                        "attributes": {"capabilityType": cap},
                        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}},
                    }
                },
            )
            print(f"  Enable {cap}: HTTP {pr.status_code}")


def get_app_id(client: AscClient) -> str:
    r = client.req("GET", f"/apps?filter[bundleId]={BUNDLE_ID}")
    if not r.ok:
        raise RuntimeError(f"App lookup failed ({r.status_code}): {r.text[:400]}")
    apps = r.json().get("data", [])
    if not apps:
        raise RuntimeError(
            f"App '{BUNDLE_ID}' does not exist in App Store Connect yet!\n"
            f"Create it once at https://appstoreconnect.apple.com/apps -> (+) New App -> Bundle ID: {BUNDLE_ID}, then re-run."
        )
    app = apps[0]
    print(f"  FOUND APP: id={app['id']} name={app['attributes'].get('name')} bundle={app['attributes'].get('bundleId')}")
    return app["id"]


def get_editable_version(client: AscClient, app_id: str):
    r = client.req("GET", f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=10")
    if not r.ok:
        raise RuntimeError(f"appStoreVersions failed ({r.status_code}): {r.text[:400]}")
    versions = r.json().get("data", [])
    editable_states = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW"}
    for v in versions:
        if v["attributes"].get("appStoreState") in editable_states:
            return v
    if versions:
        return versions[0]
    raise RuntimeError("No iOS App Store Version found.")


def update_metadata(client: AscClient, app_id: str):
    print("\n=== STEP 2: APP STORE METADATA & REVIEW INFO ===")
    # 1) App Info Localization (subtitle, privacyPolicyUrl)
    infos = client.req("GET", f"/apps/{app_id}/appInfos?limit=5").json().get("data", [])
    if infos:
        info_id = infos[0]["id"]
        locs = client.req("GET", f"/appInfos/{info_id}/appInfoLocalizations").json().get("data", [])
        en_loc = next((l for l in locs if l["attributes"].get("locale") == "en-US"), locs[0] if locs else None)
        if en_loc:
            pr = client.req(
                "PATCH",
                f"/appInfoLocalizations/{en_loc['id']}",
                json={
                    "data": {
                        "type": "appInfoLocalizations",
                        "id": en_loc["id"],
                        "attributes": {
                            "subtitle": APP_METADATA["subtitle"],
                            "privacyPolicyUrl": APP_METADATA["privacyPolicyUrl"],
                        },
                    }
                },
            )
            print(f"  AppInfoLocalization (subtitle + privacy URL): HTTP {pr.status_code}")

    # 2) Version Copyright + Version Localization
    ver = get_editable_version(client, app_id)
    ver_id = ver["id"]
    print(f"  Editable iOS version: id={ver_id} v={ver['attributes'].get('versionString')} state={ver['attributes'].get('appStoreState')}")

    cr = client.req(
        "PATCH",
        f"/appStoreVersions/{ver_id}",
        json={"data": {"type": "appStoreVersions", "id": ver_id, "attributes": {"copyright": APP_METADATA["copyright"]}}},
    )
    print(f"  Copyright update: HTTP {cr.status_code}")

    vlocs = client.req("GET", f"/appStoreVersions/{ver_id}/appStoreVersionLocalizations").json().get("data", [])
    vloc = next((l for l in vlocs if l["attributes"].get("locale") == "en-US"), vlocs[0] if vlocs else None)
    if vloc:
        vr = client.req(
            "PATCH",
            f"/appStoreVersionLocalizations/{vloc['id']}",
            json={
                "data": {
                    "type": "appStoreVersionLocalizations",
                    "id": vloc["id"],
                    "attributes": {
                        "description": APP_METADATA["description"],
                        "keywords": APP_METADATA["keywords"],
                        "promotionalText": APP_METADATA["promotionalText"],
                        "supportUrl": APP_METADATA["supportUrl"],
                        "marketingUrl": APP_METADATA["marketingUrl"],
                    },
                }
            },
        )
        print(f"  VersionLocalization (description/keywords/URLs): HTTP {vr.status_code}")
        if not vr.ok:
            print("   err:", vr.text[:400])

    # 3) App Review Detail (Demo Account + Review Notes)
    rev = APP_METADATA["review"]
    rd = client.req("GET", f"/appStoreVersions/{ver_id}/appStoreReviewDetail")
    if rd.ok and rd.json().get("data"):
        rd_id = rd.json()["data"]["id"]
        rr = client.req(
            "PATCH",
            f"/appStoreReviewDetails/{rd_id}",
            json={"data": {"type": "appStoreReviewDetails", "id": rd_id, "attributes": rev}},
        )
    else:
        rr = client.req(
            "POST",
            "/appStoreReviewDetails",
            json={
                "data": {
                    "type": "appStoreReviewDetails",
                    "attributes": rev,
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": ver_id}}},
                }
            },
        )
    print(f"  AppStoreReviewDetail (demo login + review notes): HTTP {rr.status_code}")
    if not rr.ok:
        print("   err:", rr.text[:400])


def clean_rig_display(raw_name: str, suffix: str) -> str:
    safe = format_brand_safe_name(raw_name)
    base = re.sub(r"\s*\([A-Z0-9]+\)\s*$", "", safe).strip()
    base = re.sub(r"\bCloud Node\b", "Node", base, flags=re.I)
    base = re.sub(r"\bQuantum Rack Pod\b", "Quantum Pod", base, flags=re.I)
    for repl in [
        ("Cloud", ""),
        ("Immersion", "Imm."),
        ("Quantum Pod", "Q-Pod"),
        ("Node", ""),
        ("Turbo", "T"),
    ]:
        cand = re.sub(r"\s+", " ", f"{base} {suffix}").strip()
        if len(cand) <= 30:
            return cand
        base = re.sub(r"\s+", " ", base.replace(repl[0], repl[1])).strip()
    return trim_name(f"{base} {suffix}", 30)


def load_products_from_catalog():
    with open(CATALOG_JSON, "r", encoding="utf-8") as f:
        data = json.load(f)

    miners_by_id = {str(m["_id"]): m for m in data["miners"]}
    coins_by_id = {str(c["_id"]): c for c in data["coins"]}

    non_consumables = [
        ("multicoin_adfree_lifetime", "Ad-Free VIP Pass", "Remove banner, interstitial, and app-open ads.", 2.99),
        ("unlock_coin_ltc", "Unlock Litecoin Cloud Hub", "Unlock Litecoin (LTC) remote cloud cycles.", 9.99),
        ("unlock_coin_xmr", "Unlock Monero Cloud Hub", "Unlock Monero (XMR) remote cloud cycles.", 14.99),
        ("auto_miner_btc", "BTC 24/7 Auto Miner", "Auto-restart 12h Bitcoin cloud cycles 24/7.", 29.99),
        ("auto_miner_usdt", "USDT 24/7 Auto Miner", "Auto-restart 12h Tether cloud cycles 24/7.", 29.99),
        ("auto_miner_eth", "ETH 24/7 Auto Miner", "Auto-restart 12h Ethereum cloud cycles 24/7.", 29.99),
        ("auto_miner_ltc", "LTC 24/7 Auto Miner", "Auto-restart 12h Litecoin cloud cycles 24/7.", 29.99),
        ("auto_miner_xmr", "XMR 24/7 Auto Miner", "Auto-restart 12h Monero cloud cycles 24/7.", 29.99),
    ]
    subscriptions = []

    for p in data["plans"]:
        sku = str(p.get("apple_id") or p.get("android_id") or "").split(":")[0].strip()
        if not sku:
            continue
        miner = miners_by_id.get(str(p.get("MinerId")), {})
        coin = coins_by_id.get(str(p.get("coinId") or miner.get("coinId")), {})
        sym = coin.get("symbol", "")
        raw_name = miner.get("name", sku)
        speed = miner.get("basePointsPerHour", 60)
        price = float(p.get("price", 1.99))
        own = str(p.get("ownershipType", "")).lower()
        days = int(p.get("contractDays", 30) or 30)

        if own == "own":
            display = clean_rig_display(raw_name, "Lifetime")
            desc = f"Lifetime +{speed} TH/s {sym} cloud unit."
            non_consumables.append((sku, display, desc[:45], price))
        else:
            period = "ONE_WEEK" if days <= 7 else "ONE_MONTH"
            suffix = "Weekly" if period == "ONE_WEEK" else "Monthly"
            display = clean_rig_display(raw_name, suffix)
            desc = f"{days}-day +{speed} TH/s {sym} cloud lease."
            subscriptions.append((sku, display, desc[:45], price, period))

    return non_consumables, subscriptions


def find_closest_price_point(points: list, target_usd: float):
    best = None
    best_diff = 1e9
    for pt in points:
        val = float(pt["attributes"].get("customerPrice", 0))
        diff = abs(val - target_usd)
        if diff < best_diff:
            best_diff = diff
            best = pt
    return best


def upload_review_screenshot(client: AscClient, endpoint: str, rel_key: str, rel_type: str, item_id: str, img_path: str):
    if not os.path.exists(img_path):
        return
    file_bytes = open(img_path, "rb").read()
    md5_hex = hashlib.md5(file_bytes).hexdigest()
    res = client.req(
        "POST",
        endpoint,
        json={
            "data": {
                "type": endpoint.strip("/"),
                "attributes": {"fileSize": len(file_bytes), "fileName": os.path.basename(img_path)},
                "relationships": {rel_key: {"data": {"type": rel_type, "id": item_id}}},
            }
        },
    )
    if not res.ok:
        return
    obj = res.json()["data"]
    for op in obj["attributes"].get("uploadOperations", []):
        chunk = file_bytes[op["offset"] : op["offset"] + op["length"]]
        hdrs = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
        requests.request(op["method"], op["url"], headers=hdrs, data=chunk, timeout=60)
    client.req(
        "PATCH",
        f"{endpoint}/{obj['id']}",
        json={
            "data": {
                "type": endpoint.strip("/"),
                "id": obj["id"],
                "attributes": {"uploaded": True, "sourceFileChecksum": md5_hex},
            }
        },
    )


def sync_non_consumables(client: AscClient, app_id: str):
    non_consumables, _ = load_products_from_catalog()
    print(f"\n=== STEP 3: SYNC {len(non_consumables)} NON-CONSUMABLE IAPS ===", flush=True)
    territories = [{"type": "territories", "id": t["id"]} for t in client.get_all("/territories?limit=200")]
    print(f"  Loaded {len(territories)} App Store territories.", flush=True)
    existing = {i["attributes"]["productId"]: i for i in client.get_all(f"/apps/{app_id}/inAppPurchasesV2?limit=200")}
    print(f"  Existing IAPs in App Store Connect: {len(existing)}", flush=True)

    def process_one(idx, item):
        sku, display, desc, price = item
        iap = existing.get(sku)
        if iap and iap["attributes"].get("state") == "READY_TO_SUBMIT":
            return f"  [{idx:02d}/{len(non_consumables)}] SKIP {sku} (already READY_TO_SUBMIT)", True

        if not iap:
            cr = client.req(
                "POST",
                "https://api.appstoreconnect.apple.com/v2/inAppPurchases",
                json={
                    "data": {
                        "type": "inAppPurchases",
                        "attributes": {
                            "name": trim_name(f"{display} ({sku})", 64),
                            "productId": sku,
                            "inAppPurchaseType": "NON_CONSUMABLE",
                        },
                        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
                    }
                },
            )
            if not cr.ok:
                return f"  [{idx:02d}] FAIL create {sku}: {cr.status_code} {cr.text[:200]}", False
            iap = cr.json()["data"]
        iap_id = iap["id"]

        # 1) Localization (en-US — create or polish display name if truncated earlier)
        locs = client.req("GET", f"https://api.appstoreconnect.apple.com/v2/inAppPurchases/{iap_id}/inAppPurchaseLocalizations")
        loc_list = locs.json().get("data", []) if locs.ok else []
        if not loc_list:
            lr = client.req(
                "POST",
                "/inAppPurchaseLocalizations",
                json={
                    "data": {
                        "type": "inAppPurchaseLocalizations",
                        "attributes": {"locale": "en-US", "name": display, "description": desc},
                        "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}}},
                    }
                },
            )
            if not lr.ok:
                print(f"    warn loc {sku}: {lr.status_code} {lr.text[:200]}", flush=True)
        elif loc_list[0]["attributes"].get("name") != display:
            client.req(
                "PATCH",
                f"/inAppPurchaseLocalizations/{loc_list[0]['id']}",
                json={
                    "data": {
                        "type": "inAppPurchaseLocalizations",
                        "id": loc_list[0]["id"],
                        "attributes": {"name": display, "description": desc},
                    }
                },
            )

        # 2) Availability (check actual territories list, not empty shell!)
        av_t = client.req("GET", f"/inAppPurchaseAvailabilities/{iap_id}/availableTerritories?limit=5")
        if not av_t.ok or not av_t.json().get("data"):
            av = client.req(
                "POST",
                "/inAppPurchaseAvailabilities",
                json={
                    "data": {
                        "type": "inAppPurchaseAvailabilities",
                        "attributes": {"availableInNewTerritories": True},
                        "relationships": {
                            "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                            "availableTerritories": {"data": territories},
                        },
                    }
                },
            )
            if not av.ok and av.status_code != 409:
                print(f"    warn avail {sku}: {av.status_code} {av.text[:200]}", flush=True)

        # 3) Price Schedule (check manualPrices list — iapPriceSchedule returns empty shell even when unpriced!)
        mp_get = client.req("GET", f"/inAppPurchasePriceSchedules/{iap_id}/manualPrices?limit=5")
        matched_usd = f"{price:.2f}"
        if not mp_get.ok or not mp_get.json().get("data"):
            pt = client.find_usd_price_point_fast(
                f"https://api.appstoreconnect.apple.com/v2/inAppPurchases/{iap_id}/pricePoints?filter[territory]=USA&limit=200",
                price,
            )
            if pt:
                matched_usd = pt["attributes"].get("customerPrice", matched_usd)
                ps = client.req(
                    "POST",
                    "/inAppPurchasePriceSchedules",
                    json={
                        "data": {
                            "type": "inAppPurchasePriceSchedules",
                            "relationships": {
                                "inAppPurchase": {"data": {"type": "inAppPurchases", "id": iap_id}},
                                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                                "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${price1}"}]},
                            },
                        },
                        "included": [
                            {
                                "type": "inAppPurchasePrices",
                                "id": "${price1}",
                                "attributes": {"startDate": None},
                                "relationships": {
                                    "inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap_id}},
                                    "inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": pt["id"]}},
                                },
                            }
                        ],
                    },
                )
                if not ps.ok:
                    print(f"    warn price {sku}: {ps.status_code} {ps.text[:200]}", flush=True)

        # 4) Review screenshot (upload only if missing)
        rs = client.req("GET", f"https://api.appstoreconnect.apple.com/v2/inAppPurchases/{iap_id}/appStoreReviewScreenshot")
        if not rs.ok or not rs.json().get("data"):
            upload_review_screenshot(
                client, "/inAppPurchaseAppStoreReviewScreenshots", "inAppPurchaseV2", "inAppPurchases", iap_id, IAP_REVIEW_IMG
            )

        st_r = client.req("GET", f"https://api.appstoreconnect.apple.com/v2/inAppPurchases/{iap_id}")
        state = st_r.json().get("data", {}).get("attributes", {}).get("state", "?") if st_r.ok else "?"
        return f"  [{idx:02d}/{len(non_consumables)}] {sku} (${matched_usd}) -> {display} | state={state}", state == "READY_TO_SUBMIT"

    ready_count = 0
    with ThreadPoolExecutor(max_workers=5) as ex:
        futs = [ex.submit(process_one, idx, item) for idx, item in enumerate(non_consumables, 1)]
        for fut in as_completed(futs):
            msg, ok = fut.result()
            if ok:
                ready_count += 1
            print(msg, flush=True)
    print(f"  Finished Non-Consumables READY_TO_SUBMIT: {ready_count}/{len(non_consumables)}", flush=True)


def sync_subscriptions(client: AscClient, app_id: str):
    _, subscriptions = load_products_from_catalog()
    print(f"\n=== STEP 4: SYNC {len(subscriptions)} AUTO-RENEWABLE SUBSCRIPTIONS ===", flush=True)
    territories = [{"type": "territories", "id": t["id"]} for t in client.get_all("/territories?limit=200")]
    print(f"  Loaded {len(territories)} App Store territories.", flush=True)

    groups = client.get_all(f"/apps/{app_id}/subscriptionGroups?limit=50")
    group = next((g for g in groups if g["attributes"].get("referenceName") == "MultiCoin Cloud Leases"), groups[0] if groups else None)
    if not group:
        gr = client.req(
            "POST",
            "/subscriptionGroups",
            json={
                "data": {
                    "type": "subscriptionGroups",
                    "attributes": {"referenceName": "MultiCoin Cloud Leases"},
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
                }
            },
        )
        if not gr.ok:
            raise RuntimeError(f"Create Subscription Group failed ({gr.status_code}): {gr.text[:400]}")
        group = gr.json()["data"]
        client.req(
            "POST",
            "/subscriptionGroupLocalizations",
            json={
                "data": {
                    "type": "subscriptionGroupLocalizations",
                    "attributes": {
                        "locale": "en-US",
                        "name": "MultiCoin Cloud Leases",
                        "customAppName": "MultiCoin",
                    },
                    "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": group["id"]}}},
                }
            },
        )
    gid = group["id"]
    print(f"  Subscription Group: id={gid}", flush=True)

    existing = {s["attributes"]["productId"]: s for s in client.get_all(f"/subscriptionGroups/{gid}/subscriptions?limit=200")}
    print(f"  Existing Subscriptions in Group: {len(existing)}", flush=True)

    def process_sub(idx, item):
        sku, display, desc, price, period = item
        sub = existing.get(sku)
        if sub and sub["attributes"].get("state") == "READY_TO_SUBMIT":
            return f"  [{idx:02d}/{len(subscriptions)}] SKIP {sku} (already READY_TO_SUBMIT)", True

        if not sub:
            sr = client.req(
                "POST",
                "/subscriptions",
                json={
                    "data": {
                        "type": "subscriptions",
                        "attributes": {
                            "name": trim_name(f"{display} ({sku})", 64),
                            "productId": sku,
                            "subscriptionPeriod": period,
                            "groupLevel": 1,
                        },
                        "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": gid}}},
                    }
                },
            )
            if not sr.ok:
                return f"  [{idx:02d}] FAIL create {sku}: {sr.status_code} {sr.text[:200]}", False
            sub = sr.json()["data"]
        sid = sub["id"]

        # 1) Localization
        locs = client.req("GET", f"/subscriptions/{sid}/subscriptionLocalizations")
        if locs.ok and not locs.json().get("data"):
            lr = client.req(
                "POST",
                "/subscriptionLocalizations",
                json={
                    "data": {
                        "type": "subscriptionLocalizations",
                        "attributes": {"locale": "en-US", "name": display, "description": desc},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sid}}},
                    }
                },
            )
            if not lr.ok:
                print(f"    warn loc {sku}: {lr.status_code} {lr.text[:200]}", flush=True)

        # 2) Availability (MUST be set BEFORE subscription prices — check actual territories!)
        av_t = client.req("GET", f"/subscriptionAvailabilities/{sid}/availableTerritories?limit=5")
        if not av_t.ok or not av_t.json().get("data"):
            av = client.req(
                "POST",
                "/subscriptionAvailabilities",
                json={
                    "data": {
                        "type": "subscriptionAvailabilities",
                        "attributes": {"availableInNewTerritories": True},
                        "relationships": {
                            "subscription": {"data": {"type": "subscriptions", "id": sid}},
                            "availableTerritories": {"data": territories},
                        },
                    }
                },
            )
            if not av.ok and av.status_code != 409:
                print(f"    warn avail {sku}: {av.status_code} {av.text[:200]}", flush=True)

        # 3) Worldwide Equalized Prices in 1 atomic PATCH /v1/subscriptions/{sid}
        existing_prices = client.req("GET", f"/subscriptions/{sid}/prices?limit=5")
        matched_usd = f"{price:.2f}"
        if not existing_prices.ok or not existing_prices.json().get("data"):
            pt = client.find_usd_price_point_fast(
                f"/subscriptions/{sid}/pricePoints?filter[territory]=USA&limit=200",
                price,
            )
            if pt:
                matched_usd = pt["attributes"].get("customerPrice", matched_usd)
                eqs = client.get_all(f"/subscriptionPricePoints/{pt['id']}/equalizations?limit=200")
                all_pts = [pt] + eqs
                price_refs = []
                included_prices = []
                for p_i, pp in enumerate(all_pts):
                    pid_placeholder = f"${{sp_{p_i}}}"
                    price_refs.append({"type": "subscriptionPrices", "id": pid_placeholder})
                    included_prices.append(
                        {
                            "type": "subscriptionPrices",
                            "id": pid_placeholder,
                            "attributes": {"startDate": None, "preserveCurrentPrice": False},
                            "relationships": {
                                "subscriptionPricePoint": {
                                    "data": {"type": "subscriptionPricePoints", "id": pp["id"]}
                                }
                            },
                        }
                    )
                pr = client.req(
                    "PATCH",
                    f"/subscriptions/{sid}",
                    json={
                        "data": {
                            "type": "subscriptions",
                            "id": sid,
                            "relationships": {"prices": {"data": price_refs}},
                        },
                        "included": included_prices,
                    },
                )
                if not pr.ok:
                    print(f"    warn batch price {sku}: {pr.status_code} {pr.text[:250]}", flush=True)

        # 4) Review screenshot (upload only if missing)
        rs = client.req("GET", f"/subscriptions/{sid}/appStoreReviewScreenshot")
        if not rs.ok or not rs.json().get("data"):
            upload_review_screenshot(
                client, "/subscriptionAppStoreReviewScreenshots", "subscription", "subscriptions", sid, IAP_REVIEW_IMG
            )

        st_r = client.req("GET", f"/subscriptions/{sid}")
        state = st_r.json().get("data", {}).get("attributes", {}).get("state", "?") if st_r.ok else "?"
        return f"  [{idx:02d}/{len(subscriptions)}] {sku} ({period}, ${matched_usd}) -> {display} | state={state}", state == "READY_TO_SUBMIT"

    ready_count = 0
    with ThreadPoolExecutor(max_workers=4) as ex:
        futs = [ex.submit(process_sub, idx, item) for idx, item in enumerate(subscriptions, 1)]
        for fut in as_completed(futs):
            msg, ok = fut.result()
            if ok:
                ready_count += 1
            print(msg, flush=True)
    print(f"  Finished Subscriptions READY_TO_SUBMIT: {ready_count}/{len(subscriptions)}", flush=True)


def upload_screenshots(client: AscClient, app_id: str):
    print("\n=== STEP 5: UPLOAD IPHONE 6.9\" & IPAD 13\" SCREENSHOTS ===")
    ver = get_editable_version(client, app_id)
    vlocs = client.req("GET", f"/appStoreVersions/{ver['id']}/appStoreVersionLocalizations").json().get("data", [])
    vloc = next((l for l in vlocs if l["attributes"].get("locale") == "en-US"), vlocs[0])
    vloc_id = vloc["id"]

    sets_to_upload = [
        ("APP_IPHONE_67", os.path.join(SCREENSHOTS_ROOT, "iphone_6.9")),
        ("APP_IPAD_PRO_3GEN_129", os.path.join(SCREENSHOTS_ROOT, "ipad_13")),
    ]

    existing_sets = {
        s["attributes"]["screenshotDisplayType"]: s
        for s in client.req("GET", f"/appStoreVersionLocalizations/{vloc_id}/appScreenshotSets").json().get("data", [])
    }

    for display_type, folder in sets_to_upload:
        ss_set = existing_sets.get(display_type)
        if not ss_set:
            cr = client.req(
                "POST",
                "/appScreenshotSets",
                json={
                    "data": {
                        "type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": display_type},
                        "relationships": {
                            "appStoreVersionLocalization": {
                                "data": {"type": "appStoreVersionLocalizations", "id": vloc_id}
                            }
                        },
                    }
                },
            )
            if not cr.ok:
                print(f"  FAIL create set {display_type}: {cr.status_code} {cr.text[:300]}")
                continue
            ss_set = cr.json()["data"]
        set_id = ss_set["id"]

        # Remove any stale screenshots in that set before uploading fresh ordered 1..5
        old = client.req("GET", f"/appScreenshotSets/{set_id}/appScreenshots").json().get("data", [])
        for o in old:
            client.req("DELETE", f"/appScreenshots/{o['id']}")

        files = sorted(f for f in os.listdir(folder) if f.lower().endswith(".png"))
        for fname in files:
            fpath = os.path.join(folder, fname)
            data = open(fpath, "rb").read()
            md5_hex = hashlib.md5(data).hexdigest()
            res = client.req(
                "POST",
                "/appScreenshots",
                json={
                    "data": {
                        "type": "appScreenshots",
                        "attributes": {"fileSize": len(data), "fileName": fname},
                        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}},
                    }
                },
            )
            if not res.ok:
                print(f"  FAIL reserve {display_type}/{fname}: {res.status_code} {res.text[:250]}")
                continue
            obj = res.json()["data"]
            for op in obj["attributes"].get("uploadOperations", []):
                chunk = data[op["offset"] : op["offset"] + op["length"]]
                hdrs = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
                requests.request(op["method"], op["url"], headers=hdrs, data=chunk, timeout=90)
            fin = client.req(
                "PATCH",
                f"/appScreenshots/{obj['id']}",
                json={
                    "data": {
                        "type": "appScreenshots",
                        "id": obj["id"],
                        "attributes": {"uploaded": True, "sourceFileChecksum": md5_hex},
                    }
                },
            )
            print(f"  Uploaded {display_type}/{fname}: HTTP {fin.status_code}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--step",
        choices=["all", "bundle", "metadata", "iaps", "subscriptions", "screenshots", "summary"],
        default="summary",
    )
    args = parser.parse_args()

    if args.step == "summary":
        nc, subs = load_products_from_catalog()
        print(f"Catalog ready: {len(nc)} Non-Consumables + {len(subs)} Auto-Renewable Subscriptions = {len(nc) + len(subs)} total iOS products.")
        print(f"Subtitle ({len(APP_METADATA['subtitle'])}/30): {APP_METADATA['subtitle']}")
        print(f"Keywords ({len(APP_METADATA['keywords'])}/100): {APP_METADATA['keywords']}")
        print(f"Description ({len(APP_METADATA['description'])}/4000 chars)")
        return

    client = AscClient()
    if args.step in ("all", "bundle"):
        ensure_bundle_id(client)
        if args.step == "bundle":
            return

    app_id = get_app_id(client)
    if args.step in ("all", "metadata"):
        update_metadata(client, app_id)
    if args.step in ("all", "iaps"):
        sync_non_consumables(client, app_id)
    if args.step in ("all", "subscriptions"):
        sync_subscriptions(client, app_id)
    if args.step in ("all", "screenshots"):
        upload_screenshots(client, app_id)
    print("\nALL REQUESTED APP STORE CONNECT STEPS COMPLETE!")


if __name__ == "__main__":
    main()

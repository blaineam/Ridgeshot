#!/usr/bin/env swift

// Idempotent App Store Connect Game Center setup for Ridgeshot.
//
// What it does:
//   1. Mints an ES256 JWT signed with the local .p8 key.
//   2. Looks up the Ridgeshot app by bundle ID.
//   3. Ensures a GameCenterDetail row exists on the app.
//   4. Creates each Ridgeshot leaderboard that isn't already there.
//   5. Adds the English (U.S.) localization for each.
//
// Safe to re-run — each step is GET-first, POST-only-if-missing.
//
// Reads credentials from env vars (already in zshrc):
//   ASC_API_KEY_ID    — 10-char key ID
//   ASC_API_ISSUER_ID — issuer UUID
// and finds the private key at ~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8

import Foundation
import CryptoKit

// MARK: - Config

let bundleId = "com.blainemiller.ridgeshot"
let locale = "en-US"

/// Each Ridgeshot leaderboard. `referenceName` is the internal label that
/// shows up in ASC. `vendorIdentifier` is what the in-app submit calls use
/// (`GKLeaderboard.submitScore` references it). `localizedName` is what
/// players see in the Game Center UI. The two formatter suffixes are the
/// units shown after the score ("Bob — 42 wins" vs "Bob — 42 win").
struct LeaderboardSpec {
    let referenceName: String
    let vendorIdentifier: String
    let localizedName: String
    let formatterSuffix: String
    let formatterSuffixSingular: String
}

// Ridgeshot Phase 7 leaderboards — these mirror the `*LeaderboardID`
// constants on `GameCenterManager`. If you change an ID over there,
// change it here too (the manager is the canonical source of truth;
// this script just needs to know what to provision in ASC).
let leaderboards: [LeaderboardSpec] = [
    LeaderboardSpec(
        referenceName: "Total Wins",
        vendorIdentifier: "ridgeshot.global.wins",
        localizedName: "Total Wins",
        formatterSuffix: "wins",
        formatterSuffixSingular: "win"
    ),
    // Longest confirmed shot in meters. We submit floor(distance) per
    // arrow that registers a hit — Game Center keeps the player's max.
    LeaderboardSpec(
        referenceName: "Longest Confirmed Shot",
        vendorIdentifier: "ridgeshot.longest.shot",
        localizedName: "Longest Confirmed Shot",
        formatterSuffix: "m",
        formatterSuffixSingular: "m"
    ),
    // Olympic 10-ring perfect shots — counter board (resubmitted as
    // running total each time we hit a fresh ten on a paper target).
    LeaderboardSpec(
        referenceName: "Olympic 10-Ring Hits",
        vendorIdentifier: "ridgeshot.tenring.count",
        localizedName: "Olympic 10-Ring Hits",
        formatterSuffix: "tens",
        formatterSuffixSingular: "ten"
    ),
    // Accuracy stored as basis points so we can use INTEGER formatter:
    // 8742 → "87.42%". The trailing "/100" suffix nudges the displayed
    // value (Game Center divides by 100 when the formatter is set to
    // INTEGER with this suffix style).
    LeaderboardSpec(
        referenceName: "Accuracy (basis points)",
        vendorIdentifier: "ridgeshot.accuracy.percent",
        localizedName: "Accuracy",
        formatterSuffix: "bp",
        formatterSuffixSingular: "bp"
    ),
    LeaderboardSpec(
        referenceName: "Season High",
        vendorIdentifier: "ridgeshot.season.score",
        localizedName: "Season High",
        formatterSuffix: "points",
        formatterSuffixSingular: "point"
    )
]

// MARK: - Env + key

guard
    let keyId = ProcessInfo.processInfo.environment["ASC_API_KEY_ID"],
    !keyId.isEmpty
else {
    print("✗ ASC_API_KEY_ID not set in environment.")
    exit(1)
}
guard
    let issuerId = ProcessInfo.processInfo.environment["ASC_API_ISSUER_ID"],
    !issuerId.isEmpty
else {
    print("✗ ASC_API_ISSUER_ID not set in environment.")
    exit(1)
}

let home = FileManager.default.homeDirectoryForCurrentUser.path
let p8Path = "\(home)/.appstoreconnect/private_keys/AuthKey_\(keyId).p8"
guard FileManager.default.fileExists(atPath: p8Path) else {
    print("✗ Private key not found at \(p8Path)")
    exit(1)
}

// MARK: - JWT

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "=", with: "")
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
}

func mintJWT() throws -> String {
    let pem = try String(contentsOfFile: p8Path, encoding: .utf8)
    let key = try P256.Signing.PrivateKey(pemRepresentation: pem)

    let header: [String: Any] = ["alg": "ES256", "kid": keyId, "typ": "JWT"]
    let now = Date().timeIntervalSince1970
    let payload: [String: Any] = [
        "iss": issuerId,
        "iat": Int(now),
        "exp": Int(now + 18 * 60),     // App Store Connect caps at 20m; pad a bit under
        "aud": "appstoreconnect-v1"
    ]

    let headerData = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
    let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let signingInput = "\(base64URL(headerData)).\(base64URL(payloadData))"
    let signature = try key.signature(for: Data(signingInput.utf8))
    return "\(signingInput).\(base64URL(signature.rawRepresentation))"
}

let token: String
do {
    token = try mintJWT()
} catch {
    print("✗ Failed to mint JWT: \(error)")
    exit(1)
}

// MARK: - HTTP

struct APIError: Error, CustomStringConvertible {
    let status: Int
    let body: String
    var description: String { "HTTP \(status): \(body)" }
}

func apiRequest(method: String, path: String, body: Any? = nil) throws -> Any? {
    guard
        let components = URLComponents(string: "https://api.appstoreconnect.apple.com\(path)"),
        let url = components.url
    else {
        throw APIError(status: 0, body: "bad URL: \(path)")
    }
    var req = URLRequest(url: url)
    req.httpMethod = method
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let body = body {
        req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
    }

    let semaphore = DispatchSemaphore(value: 0)
    var outData: Data?
    var outStatus = 0
    var outError: Error?
    URLSession.shared.dataTask(with: req) { data, response, err in
        outData = data
        if let http = response as? HTTPURLResponse { outStatus = http.statusCode }
        outError = err
        semaphore.signal()
    }.resume()
    semaphore.wait()

    if let outError = outError { throw outError }
    let data = outData ?? Data()
    if outStatus >= 400 {
        let body = String(data: data, encoding: .utf8) ?? "<binary>"
        throw APIError(status: outStatus, body: body)
    }
    if data.isEmpty { return nil }
    return try JSONSerialization.jsonObject(with: data, options: [])
}

func dataArray(_ resp: Any?) -> [[String: Any]] {
    ((resp as? [String: Any])?["data"] as? [[String: Any]]) ?? []
}
func dataObject(_ resp: Any?) -> [String: Any]? {
    (resp as? [String: Any])?["data"] as? [String: Any]
}
func id(_ obj: [String: Any]?) -> String? { obj?["id"] as? String }

// MARK: - 1. Find the app

print("→ Looking up app for bundle ID \(bundleId)…")
let appsResp: Any?
do {
    appsResp = try apiRequest(method: "GET", path: "/v1/apps?filter%5BbundleId%5D=\(bundleId)")
} catch {
    print("✗ Lookup failed: \(error)")
    exit(2)
}
let apps = dataArray(appsResp)
guard let app = apps.first, let appId = id(app) else {
    print("✗ No app found in App Store Connect with bundle ID \(bundleId).")
    print("  Create the app at https://appstoreconnect.apple.com/apps first.")
    exit(2)
}
print("   app ID: \(appId)")

// MARK: - 2. Ensure Game Center detail exists

print("→ Checking Game Center detail…")
var detailId: String?
do {
    let resp = try apiRequest(method: "GET", path: "/v1/apps/\(appId)/gameCenterDetail")
    if let obj = dataObject(resp), let did = id(obj) {
        detailId = did
        print("   detail ID: \(did) (existing)")
    }
} catch let e as APIError where e.status == 404 {
    // No detail yet — fall through to POST.
} catch {
    print("✗ Game Center detail GET failed: \(error)")
    exit(3)
}

if detailId == nil {
    print("   none yet — creating…")
    do {
        let resp = try apiRequest(method: "POST", path: "/v1/gameCenterDetails", body: [
            "data": [
                "type": "gameCenterDetails",
                "relationships": [
                    "app": ["data": ["type": "apps", "id": appId]]
                ]
            ]
        ])
        if let obj = dataObject(resp), let did = id(obj) {
            detailId = did
            print("   detail ID: \(did) (created)")
        }
    } catch {
        print("✗ Could not create Game Center detail: \(error)")
        print("  Tip: in App Store Connect, open the app → Services → Game Center")
        print("       and toggle it on manually, then re-run this script.")
        exit(3)
    }
}

guard let detailId = detailId else {
    print("✗ Could not resolve game center detail.")
    exit(3)
}

// MARK: - 3. List existing leaderboards once (shared across iterations)

print("→ Fetching existing leaderboards on the app…")
var existingByVendorId: [String: String] = [:]
do {
    let resp = try apiRequest(
        method: "GET",
        path: "/v1/gameCenterDetails/\(detailId)/gameCenterLeaderboards?limit=200"
    )
    for obj in dataArray(resp) {
        let attrs = obj["attributes"] as? [String: Any]
        if let vid = attrs?["vendorIdentifier"] as? String, let lid = id(obj) {
            existingByVendorId[vid] = lid
        }
    }
    print("   found \(existingByVendorId.count) existing leaderboard(s)")
} catch {
    print("✗ Could not list existing leaderboards: \(error)")
    exit(4)
}

// MARK: - 4. Create + localize each leaderboard in the spec list

func ensureLeaderboard(_ spec: LeaderboardSpec) {
    print("→ \(spec.vendorIdentifier) (\(spec.referenceName))…")

    var leaderboardId: String? = existingByVendorId[spec.vendorIdentifier]
    if let lid = leaderboardId {
        print("   exists (\(lid))")
    } else {
        print("   creating…")
        do {
            let resp = try apiRequest(method: "POST", path: "/v1/gameCenterLeaderboards", body: [
                "data": [
                    "type": "gameCenterLeaderboards",
                    "attributes": [
                        "referenceName": spec.referenceName,
                        "vendorIdentifier": spec.vendorIdentifier,
                        "defaultFormatter": "INTEGER",
                        "submissionType": "BEST_SCORE",
                        "scoreSortType": "DESC",
                        "scoreRangeStart": "0",
                        "scoreRangeEnd": "999999999"
                    ],
                    "relationships": [
                        "gameCenterDetail": [
                            "data": ["type": "gameCenterDetails", "id": detailId]
                        ]
                    ]
                ]
            ])
            if let obj = dataObject(resp), let lid = id(obj) {
                leaderboardId = lid
                print("   created (\(lid))")
            }
        } catch {
            print("   ✗ create failed: \(error)")
            return
        }
    }

    guard let leaderboardId = leaderboardId else { return }

    // Localization
    do {
        let existing = try apiRequest(
            method: "GET",
            path: "/v1/gameCenterLeaderboards/\(leaderboardId)/localizations"
        )
        let hasEnglish = dataArray(existing).contains { obj in
            ((obj["attributes"] as? [String: Any])?["locale"] as? String) == locale
        }
        if hasEnglish {
            print("   localization: already has \(locale)")
        } else {
            _ = try apiRequest(method: "POST", path: "/v1/gameCenterLeaderboardLocalizations", body: [
                "data": [
                    "type": "gameCenterLeaderboardLocalizations",
                    "attributes": [
                        "locale": locale,
                        "name": spec.localizedName,
                        "formatterSuffix": spec.formatterSuffix,
                        "formatterSuffixSingular": spec.formatterSuffixSingular
                    ],
                    "relationships": [
                        "gameCenterLeaderboard": [
                            "data": ["type": "gameCenterLeaderboards", "id": leaderboardId]
                        ]
                    ]
                ]
            ])
            print("   localization: created \(locale)")
        }
    } catch {
        print("   ⚠ localization failed (continuing): \(error)")
    }
}

for spec in leaderboards {
    ensureLeaderboard(spec)
}

print("")
print("✓ Done.")
print("   app: \(appId)")
print("   gameCenterDetail: \(detailId)")
print("   leaderboards configured: \(leaderboards.count)")
for spec in leaderboards {
    print("     • \(spec.vendorIdentifier)")
}

#!/usr/bin/env python3
"""DeepSync WAN v3.1 Blind Signaling & Rotating Mailbox Server."""

from __future__ import annotations

import argparse
import hashlib
import hmac
import ipaddress
import json
import re
import secrets
import sys
import threading
import time
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import urlparse

MAX_BODY_BYTES = 4096
MAX_OFFER_BLOB_BYTES = 1024
MAX_MAILBOX_BLOB_BYTES = 1024
MAX_MAILBOX_QUERY = 3
RESERVED_TTL_SEC = 60
PUBLISH_IDEMPOTENT_SEC = 60
OPEN_TTL_SEC = 300
CLAIM_REPLAY_SEC = 15
MAILBOX_TTL_SEC = 900
RATE_WINDOW_SEC = 10.0
RATE_MAX_HITS = 5

HEX32_RE = re.compile(r"^[0-9a-f]{32}$")
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
NONCE24_RE = re.compile(r"^[0-9a-f]{24}$")


def _sha256_bytes(*parts: bytes) -> bytes:
    h = hashlib.sha256()
    for part in parts:
        h.update(part)
    return h.digest()


def _source_rate_key(client_ip: str) -> str:
    try:
        addr = ipaddress.ip_address(client_ip)
        if isinstance(addr, ipaddress.IPv6Address):
            return str(ipaddress.IPv6Network(f"{addr}/64", strict=False))
        return str(addr)
    except ValueError:
        return client_ip or "unknown"


@dataclass
class OfferRecord:
    offer_id: str
    state: str
    reserve_salt: bytes
    reserve_token_hash: bytes
    created_at: float
    expires_at: float
    pair_session_id: str = ""
    auth_salt: bytes = b""
    stored_auth_hash: bytes = b""
    publish_body_sha256: str = ""
    published_at: float = 0.0
    nonce_hex: str = ""
    offer_blob_b64: str = ""
    claimed_by_nonce: str = ""
    claimed_at: float = 0.0


@dataclass
class MailboxRecord:
    mailbox_id: str
    blob_b64: str
    expires_at: float


@dataclass
class SignalingState:
    offers: dict[str, OfferRecord] = field(default_factory=dict)
    mailboxes: dict[str, MailboxRecord] = field(default_factory=dict)
    claim_rates: dict[str, list[float]] = field(default_factory=dict)
    reserve_rates: dict[str, list[float]] = field(default_factory=dict)
    lock: threading.Lock = field(default_factory=threading.Lock)

    def now_sec(self) -> float:
        return time.time()

    def _purge_expired_locked(self, now: float) -> None:
        for oid in [k for k, v in self.offers.items() if now >= v.expires_at]:
            del self.offers[oid]
        for mid in [k for k, v in self.mailboxes.items() if now >= v.expires_at]:
            del self.mailboxes[mid]

    def _check_rate_locked(
        self, table: dict[str, list[float]], key: str, now: float, max_hits: int
    ) -> bool:
        hits = [t for t in table.get(key, []) if now - t < RATE_WINDOW_SEC]
        if len(hits) >= max_hits:
            table[key] = hits
            return False
        hits.append(now)
        table[key] = hits
        if len(table) > 4096:
            table.clear()
        return True

    def _with_time(self, payload: dict[str, Any], now: float) -> dict[str, Any]:
        out = dict(payload)
        out["serverUtcSec"] = int(now)
        return out

    def health(self) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        with self.lock:
            self._purge_expired_locked(now)
            return 200, self._with_time(
                {
                    "ok": True,
                    "version": 3,
                    "offersActive": len(self.offers),
                    "mailboxesActive": len(self.mailboxes),
                },
                now,
            )

    def reserve_offer(self, client_ip: str) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        with self.lock:
            self._purge_expired_locked(now)
            if not self._check_rate_locked(
                self.reserve_rates, _source_rate_key(client_ip), now, max_hits=10
            ):
                return 429, self._with_time({"error": "rate_limited"}, now)
            while True:
                offer_id = secrets.token_hex(16)
                if offer_id not in self.offers:
                    break
            reserve_token = secrets.token_hex(32)
            salt = secrets.token_bytes(16)
            self.offers[offer_id] = OfferRecord(
                offer_id=offer_id,
                state="RESERVED",
                reserve_salt=salt,
                reserve_token_hash=_sha256_bytes(salt, bytes.fromhex(reserve_token)),
                created_at=now,
                expires_at=now + RESERVED_TTL_SEC,
            )
            return 201, self._with_time(
                {
                    "offerId": offer_id,
                    "reserveToken": reserve_token,
                    "state": "RESERVED",
                    "expiresInSec": RESERVED_TTL_SEC,
                },
                now,
            )

    def publish_offer(
        self, offer_id: str, raw_body: bytes, body: dict[str, Any]
    ) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        if not HEX32_RE.match(offer_id):
            return 400, self._with_time({"error": "invalid_offer_id"}, now)
        reserve_tok = str(body.get("reserveToken", "")).lower()
        pair_sid = str(body.get("pairSessionId", "")).lower()
        claim_auth_hex = str(body.get("claimAuthToken", "")).lower()
        nonce_hex = str(body.get("nonceHex", "")).lower()
        blob_b64 = str(body.get("offerBlobB64", ""))
        if (
            not HEX64_RE.match(reserve_tok)
            or not HEX32_RE.match(pair_sid)
            or not HEX64_RE.match(claim_auth_hex)
            or not NONCE24_RE.match(nonce_hex)
        ):
            return 400, self._with_time({"error": "invalid_publish_params"}, now)
        if len(blob_b64.encode("ascii", errors="replace")) > MAX_OFFER_BLOB_BYTES * 2:
            return 413, self._with_time({"error": "offer_blob_too_large"}, now)
        body_digest = hashlib.sha256(raw_body).hexdigest()
        with self.lock:
            self._purge_expired_locked(now)
            rec = self.offers.get(offer_id)
            if rec is None:
                return 404, self._with_time({"error": "offer_not_found"}, now)
            if not hmac.compare_digest(
                _sha256_bytes(rec.reserve_salt, bytes.fromhex(reserve_tok)),
                rec.reserve_token_hash,
            ):
                return 403, self._with_time({"error": "invalid_reserve_auth"}, now)
            if rec.state == "RESERVED":
                auth_salt = secrets.token_bytes(16)
                rec.pair_session_id = pair_sid
                rec.auth_salt = auth_salt
                rec.stored_auth_hash = _sha256_bytes(auth_salt, bytes.fromhex(claim_auth_hex))
                rec.publish_body_sha256 = body_digest
                rec.published_at = now
                rec.nonce_hex = nonce_hex
                rec.offer_blob_b64 = blob_b64
                rec.state = "OPEN"
                rec.expires_at = now + OPEN_TTL_SEC
                return 200, self._with_time(
                    {"offerId": offer_id, "state": "OPEN", "expiresInSec": OPEN_TTL_SEC},
                    now,
                )
            if (
                rec.state == "OPEN"
                and (now - rec.published_at) <= PUBLISH_IDEMPOTENT_SEC
                and hmac.compare_digest(rec.publish_body_sha256, body_digest)
            ):
                return 200, self._with_time(
                    {"offerId": offer_id, "state": "OPEN", "idempotentReplay": True},
                    now,
                )
            return 409, self._with_time({"error": "offer_state_conflict"}, now)

    def claim_offer(
        self, offer_id: str, client_ip: str, body: dict[str, Any]
    ) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        if not HEX32_RE.match(offer_id):
            return 400, self._with_time({"error": "invalid_offer_id"}, now)
        claim_auth_hex = str(body.get("claimAuthToken", "")).lower()
        joiner_nonce = str(body.get("joinerClaimNonce", "")).lower()
        if not HEX64_RE.match(claim_auth_hex) or not HEX32_RE.match(joiner_nonce):
            return 400, self._with_time({"error": "invalid_claim_params"}, now)
        with self.lock:
            self._purge_expired_locked(now)
            rkey = f"{_source_rate_key(client_ip)}|{offer_id}"
            if not self._check_rate_locked(
                self.claim_rates, rkey, now, max_hits=RATE_MAX_HITS
            ):
                return 429, self._with_time({"error": "rate_limited"}, now)
            rec = self.offers.get(offer_id)
            if rec is None or rec.state == "RESERVED":
                return 404, self._with_time({"error": "offer_not_found"}, now)
            if not hmac.compare_digest(
                _sha256_bytes(rec.auth_salt, bytes.fromhex(claim_auth_hex)),
                rec.stored_auth_hash,
            ):
                return 403, self._with_time({"error": "claim_auth_failed"}, now)
            if rec.state == "OPEN":
                rec.state = "CLAIMED"
                rec.claimed_by_nonce = joiner_nonce
                rec.claimed_at = now
                return 200, self._with_time(
                    {
                        "offerId": rec.offer_id,
                        "pairSessionId": rec.pair_session_id,
                        "joinerClaimNonce": joiner_nonce,
                        "nonceHex": rec.nonce_hex,
                        "offerBlobB64": rec.offer_blob_b64,
                    },
                    now,
                )
            if (
                rec.state == "CLAIMED"
                and hmac.compare_digest(rec.claimed_by_nonce, joiner_nonce)
                and (now - rec.claimed_at) <= CLAIM_REPLAY_SEC
            ):
                return 200, self._with_time(
                    {
                        "offerId": rec.offer_id,
                        "pairSessionId": rec.pair_session_id,
                        "joinerClaimNonce": joiner_nonce,
                        "nonceHex": rec.nonce_hex,
                        "offerBlobB64": rec.offer_blob_b64,
                        "idempotentReplay": True,
                    },
                    now,
                )
            return 409, self._with_time({"error": "already_claimed"}, now)

    def put_mailbox(self, mailbox_id: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        if not HEX64_RE.match(mailbox_id):
            return 400, self._with_time({"error": "invalid_mailbox_id"}, now)
        blob_b64 = str(body.get("blobB64", ""))
        if not blob_b64 or len(blob_b64.encode("ascii", errors="replace")) > MAX_MAILBOX_BLOB_BYTES * 2:
            return 413, self._with_time({"error": "mailbox_blob_size_invalid"}, now)
        with self.lock:
            self._purge_expired_locked(now)
            self.mailboxes[mailbox_id] = MailboxRecord(
                mailbox_id=mailbox_id, blob_b64=blob_b64, expires_at=now + MAILBOX_TTL_SEC
            )
            return 200, self._with_time({"ok": True, "ttlSec": MAILBOX_TTL_SEC}, now)

    def query_mailboxes(self, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        now = self.now_sec()
        ids = body.get("mailboxIds")
        if not isinstance(ids, list) or len(ids) == 0 or len(ids) > MAX_MAILBOX_QUERY:
            return 400, self._with_time({"error": "mailbox_query_must_have_1_to_3_ids"}, now)
        items: list[dict[str, Any]] = []
        with self.lock:
            self._purge_expired_locked(now)
            for raw_id in ids:
                mid = str(raw_id).lower()
                if not HEX64_RE.match(mid):
                    return 400, self._with_time({"error": "invalid_mailbox_id"}, now)
                rec = self.mailboxes.get(mid)
                if rec is not None:
                    items.append({"mailboxId": mid, "blobB64": rec.blob_b64})
        return 200, self._with_time({"records": items}, now)


def create_server(host: str, port: int, state: SignalingState | None = None) -> ThreadingHTTPServer:
    svc = state if state is not None else SignalingState()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: Any) -> None:
            return

        def _send_json(self, code: int, obj: dict[str, Any]) -> None:
            data = json.dumps(obj, separators=(",", ":")).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def _read_json(self) -> tuple[bool, bytes, dict[str, Any]]:
            try:
                cl = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                self._send_json(400, {"error": "invalid_content_length", "serverUtcSec": int(svc.now_sec())})
                return False, b"", {}
            if cl < 0 or cl > MAX_BODY_BYTES:
                self._send_json(413, {"error": "payload_too_large", "serverUtcSec": int(svc.now_sec())})
                return False, b"", {}
            raw = self.rfile.read(cl) if cl > 0 else b"{}"
            try:
                obj = json.loads(raw.decode("utf-8"))
                if not isinstance(obj, dict):
                    raise ValueError("not object")
            except (UnicodeDecodeError, ValueError, json.JSONDecodeError):
                self._send_json(400, {"error": "invalid_json", "serverUtcSec": int(svc.now_sec())})
                return False, b"", {}
            return True, raw, obj

        def do_GET(self) -> None:
            if urlparse(self.path).path == "/v3/health":
                code, obj = svc.health()
                self._send_json(code, obj)
                return
            self._send_json(404, {"error": "not_found", "serverUtcSec": int(svc.now_sec())})

        def do_POST(self) -> None:
            path = urlparse(self.path).path
            ok, _raw, body = self._read_json()
            if not ok:
                return
            cip = self.client_address[0] if self.client_address else ""
            if path == "/v3/pair/offers/reserve":
                code, obj = svc.reserve_offer(cip)
                self._send_json(code, obj)
                return
            m = re.match(r"^/v3/pair/offers/([0-9a-f]{32})/claim$", path)
            if m:
                code, obj = svc.claim_offer(m.group(1), cip, body)
                self._send_json(code, obj)
                return
            if path == "/v3/rv/mailbox/query":
                code, obj = svc.query_mailboxes(body)
                self._send_json(code, obj)
                return
            self._send_json(404, {"error": "not_found", "serverUtcSec": int(svc.now_sec())})

        def do_PUT(self) -> None:
            path = urlparse(self.path).path
            ok, raw, body = self._read_json()
            if not ok:
                return
            m = re.match(r"^/v3/pair/offers/([0-9a-f]{32})$", path)
            if m:
                code, obj = svc.publish_offer(m.group(1), raw, body)
                self._send_json(code, obj)
                return
            m2 = re.match(r"^/v3/rv/mailbox/([0-9a-f]{64})$", path)
            if m2:
                code, obj = svc.put_mailbox(m2.group(1), body)
                self._send_json(code, obj)
                return
            self._send_json(404, {"error": "not_found", "serverUtcSec": int(svc.now_sec())})

    return ThreadingHTTPServer((host, port), Handler)


def main() -> int:
    parser = argparse.ArgumentParser(description="DeepSync WAN v3.1 blind signaling server")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8089)
    args = parser.parse_args()
    srv = create_server(args.host, args.port)
    sys.stdout.write(f"SIGNALING_V3_READY port={srv.server_address[1]}\n")
    sys.stdout.flush()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

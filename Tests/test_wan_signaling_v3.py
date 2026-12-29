#!/usr/bin/env python3
"""Deterministic adversarial test suite for DeepSync WAN v3.1 blind signaling server."""

from __future__ import annotations

import base64
import concurrent.futures
import importlib.util
import json
import pathlib
import secrets
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
import zipfile


def _load_signaling_server():
    script_path = pathlib.Path(__file__).resolve().parent.parent / "scripts" / "signaling_server.py"
    spec = importlib.util.spec_from_file_location("signaling_server", script_path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Failed to load {script_path}")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["signaling_server"] = mod
    spec.loader.exec_module(mod)
    return mod


def _drl3_pack(op: int, seq: int, payload: bytes) -> bytes:
    hdr = b"DRL3" + struct.pack(">BBHII", op, 0, 0, seq, len(payload))
    return hdr + payload


def _recv_exact(sock: socket.socket, count: int) -> bytes:
    buf = bytearray()
    while len(buf) < count:
        chunk = sock.recv(count - len(buf))
        if not chunk:
            raise EOFError("socket closed early")
        buf.extend(chunk)
    return bytes(buf)


def _drl3_recv(sock: socket.socket) -> tuple[int, int, bytes]:
    hdr = _recv_exact(sock, 16)
    if hdr[:4] != b"DRL3":
        raise ValueError(f"Bad DRL3 magic: {hdr[:4]!r}")
    op, _flags, _resv, seq, plen = struct.unpack(">BBHII", hdr[4:])
    payload = _recv_exact(sock, plen) if plen else b""
    return op, seq, payload


class TestWanSignalingV3(unittest.TestCase):
    def setUp(self) -> None:
        self.signaling_server = _load_signaling_server()
        self.state = self.signaling_server.SignalingState()
        self.server = self.signaling_server.create_server("127.0.0.1", 0, self.state)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=3)

    def _req(self, method: str, path: str, payload: dict | None = None, raw: bytes | None = None) -> tuple[int, dict]:
        url = f"http://127.0.0.1:{self.port}{path}"
        data = raw if raw is not None else (json.dumps(payload).encode("utf-8") if payload is not None else None)
        headers = {"Content-Type": "application/json"} if data is not None else {}
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read().decode("utf-8"))

    def _reserve_and_publish(self) -> tuple[str, str, str, str]:
        code, res = self._req("POST", "/v3/pair/offers/reserve", {})
        self.assertEqual(code, 201)
        self.assertIn("serverUtcSec", res)
        oid = res["offerId"]
        rtok = res["reserveToken"]
        psid = secrets.token_hex(16)
        auth_tok = secrets.token_hex(32)
        pub = {
            "reserveToken": rtok,
            "pairSessionId": psid,
            "claimAuthToken": auth_tok,
            "nonceHex": secrets.token_hex(12),
            "offerBlobB64": base64.b64encode(b"encrypted-offer-blob").decode("ascii"),
        }
        code, pres = self._req("PUT", f"/v3/pair/offers/{oid}", pub)
        self.assertEqual(code, 200)
        # Idempotent exact retry returns 200; mutated replay returns 409
        code_rep, rep = self._req("PUT", f"/v3/pair/offers/{oid}", pub)
        self.assertEqual(code_rep, 200)
        self.assertTrue(rep.get("idempotentReplay"))
        bad_pub = dict(pub)
        bad_pub["offerBlobB64"] = base64.b64encode(b"tampered").decode("ascii")
        code_mut, _ = self._req("PUT", f"/v3/pair/offers/{oid}", bad_pub)
        self.assertEqual(code_mut, 409)
        return oid, auth_tok, psid, rtok

    def test_no_pass_the_hash_and_atomic_10way_claim(self) -> None:
        oid, auth_tok, psid, _ = self._reserve_and_publish()
        # Verify server does NOT hold raw claimAuthToken
        rec = self.state.offers[oid]
        self.assertNotIn(bytes.fromhex(auth_tok), rec.stored_auth_hash)
        # Passing stored_auth_hash hex directly MUST FAIL (no pass-the-hash)
        pth_code, _ = self._req(
            "POST",
            f"/v3/pair/offers/{oid}/claim",
            {"claimAuthToken": rec.stored_auth_hash.hex(), "joinerClaimNonce": secrets.token_hex(16)},
        )
        self.assertEqual(pth_code, 403)

        # 10 concurrent legitimate claims -> strictly 1 wins (200), 9 conflict (409)
        nonces = [secrets.token_hex(16) for _ in range(10)]
        self.state.claim_rates.clear()
        orig_max = self.signaling_server.RATE_MAX_HITS
        self.signaling_server.RATE_MAX_HITS = 50
        try:
            def do_claim(n: str) -> tuple[int, dict, str]:
                c, d = self._req(
                    "POST",
                    f"/v3/pair/offers/{oid}/claim",
                    {"claimAuthToken": auth_tok, "joinerClaimNonce": n},
                )
                return c, d, n

            with concurrent.futures.ThreadPoolExecutor(max_workers=10) as ex:
                results = list(ex.map(do_claim, nonces))
        finally:
            self.signaling_server.RATE_MAX_HITS = orig_max

        winners = [r for r in results if r[0] == 200]
        conflicts = [r for r in results if r[0] == 409]
        self.assertEqual(len(winners), 1)
        self.assertEqual(len(conflicts), 9)
        self.assertEqual(winners[0][1]["pairSessionId"], psid)

        # Winner idempotent replay succeeds within 15s (before restoring strict rate cap)
        self.state.claim_rates.clear()
        win_nonce = winners[0][2]
        code_rep, rep = self._req(
            "POST",
            f"/v3/pair/offers/{oid}/claim",
            {"claimAuthToken": auth_tok, "joinerClaimNonce": win_nonce},
        )
        self.assertEqual(code_rep, 200)
        self.assertTrue(rep.get("idempotentReplay"))

    def test_no_3fail_dos_offer_deletion(self) -> None:
        oid, auth_tok, _psid, _ = self._reserve_and_publish()
        # 50 bad guesses (triggering 403/429) must NOT destroy OPEN offer
        for _ in range(50):
            c, _ = self._req(
                "POST",
                f"/v3/pair/offers/{oid}/claim",
                {"claimAuthToken": secrets.token_hex(32), "joinerClaimNonce": secrets.token_hex(16)},
            )
            self.assertIn(c, (403, 429))
        self.assertEqual(self.state.offers[oid].state, "OPEN")
        # After rate window clears, true Joiner still succeeds
        self.state.claim_rates.clear()
        c_ok, _ = self._req(
            "POST",
            f"/v3/pair/offers/{oid}/claim",
            {"claimAuthToken": auth_tok, "joinerClaimNonce": secrets.token_hex(16)},
        )
        self.assertEqual(c_ok, 200)

    def test_body_size_cap_and_mailbox_limits(self) -> None:
        big = b'{"x":"' + (b"a" * 5000) + b'"}'
        c_big, _ = self._req("POST", "/v3/rv/mailbox/query", raw=big)
        self.assertEqual(c_big, 413)

        ids = [secrets.token_hex(32) for _ in range(4)]
        c_4, _ = self._req("POST", "/v3/rv/mailbox/query", {"mailboxIds": ids})
        self.assertEqual(c_4, 400)

        m_id = ids[0]
        blob = base64.b64encode(b"opaque-ciphertext").decode("ascii")
        c_put, _ = self._req("PUT", f"/v3/rv/mailbox/{m_id}", {"blobB64": blob})
        self.assertEqual(c_put, 200)
        c_q, qres = self._req("POST", "/v3/rv/mailbox/query", {"mailboxIds": ids[:3]})
        self.assertEqual(c_q, 200)
        self.assertEqual(len(qres["records"]), 1)
        self.assertEqual(qres["records"][0]["blobB64"], blob)

    def test_packaged_deepsync_relay_exe_drl3_stream_and_cap(self) -> None:
        relay_zip = pathlib.Path(__file__).resolve().parent.parent / "dist" / "DeepSync-Relay-win64.zip"
        self.assertTrue(relay_zip.is_file(), f"Missing packaged relay zip: {relay_zip}")
        with tempfile.TemporaryDirectory() as tmpdir:
            with zipfile.ZipFile(relay_zip, "r") as zf:
                zf.extract("DeepSyncRelay.exe", tmpdir)
            relay_exe = pathlib.Path(tmpdir) / "DeepSyncRelay.exe"
            proc = subprocess.Popen(
                [str(relay_exe), "--listen-host", "127.0.0.1", "--listen-port", "0"],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
            )
            try:
                assert proc.stdout is not None
                banner = proc.stdout.readline().strip()
                self.assertTrue(banner.startswith("RELAY_DRL3_READY port="), f"Bad relay banner: {banner!r}")
                port = int(banner.split("=", 1)[1])

                chan = secrets.token_bytes(32)
                host_nonce = secrets.token_bytes(16)
                join_nonce = secrets.token_bytes(16)
                payload = bytes((i * 29) & 0xFF for i in range(150000))

                with socket.create_connection(("127.0.0.1", port), timeout=5) as s_host, \
                        socket.create_connection(("127.0.0.1", port), timeout=5) as s_join:
                    s_host.settimeout(5)
                    s_join.settimeout(5)
                    s_host.sendall(_drl3_pack(1, 0, chan + host_nonce))
                    s_join.sendall(_drl3_pack(2, 0, chan + join_nonce))
                    op_h, seq_h, ready_h = _drl3_recv(s_host)
                    op_j, seq_j, ready_j = _drl3_recv(s_join)
                    self.assertEqual((op_h, seq_h), (3, 0))
                    self.assertEqual((op_j, seq_j), (3, 0))
                    self.assertEqual(ready_h, ready_j)
                    self.assertEqual(ready_h[16:32], host_nonce)
                    self.assertEqual(ready_h[32:48], join_nonce)

                    # Send 3 DRL3_OP_DATA fragments (64K + 64K + remainder) + half-close
                    tx_seq = 1
                    for off in range(0, len(payload), 65536):
                        s_join.sendall(_drl3_pack(4, tx_seq, payload[off:off + 65536]))
                        tx_seq += 1
                    s_join.sendall(_drl3_pack(7, tx_seq, b""))

                    got = bytearray()
                    rx_seq = 1
                    while True:
                        op, seq, data = _drl3_recv(s_host)
                        self.assertEqual(seq, rx_seq)
                        rx_seq += 1
                        if op == 7:
                            break
                        self.assertEqual(op, 4)
                        got.extend(data)
                    self.assertEqual(bytes(got), payload)

                # Oversized >64 KiB DATA frame header must be dropped immediately
                with socket.create_connection(("127.0.0.1", port), timeout=5) as s_bad:
                    s_bad.settimeout(3)
                    s_bad.sendall(b"DRL3" + struct.pack(">BBHII", 1, 0, 0, 0, 70000))
                    self.assertEqual(s_bad.recv(64), b"")
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)
                if proc.stdout is not None:
                    proc.stdout.close()
                if proc.stderr is not None:
                    proc.stderr.close()

    def test_relay_bind_timeout_vs_joiner_race_no_crash(self) -> None:
        relay_zip = pathlib.Path(__file__).resolve().parent.parent / "dist" / "DeepSync-Relay-win64.zip"
        self.assertTrue(relay_zip.is_file(), f"Missing packaged relay zip: {relay_zip}")
        with tempfile.TemporaryDirectory() as tmpdir:
            with zipfile.ZipFile(relay_zip, "r") as zf:
                zf.extract("DeepSyncRelay.exe", tmpdir)
            relay_exe = pathlib.Path(tmpdir) / "DeepSyncRelay.exe"
            proc = subprocess.Popen(
                [
                    str(relay_exe),
                    "--listen-host",
                    "127.0.0.1",
                    "--listen-port",
                    "0",
                    "--bind-timeout-ms",
                    "80",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                encoding="utf-8",
            )
            try:
                assert proc.stdout is not None
                banner = proc.stdout.readline().strip()
                self.assertTrue(banner.startswith("RELAY_DRL3_READY port="), f"Bad relay banner: {banner!r}")
                port = int(banner.split("=", 1)[1])

                # 20 rounds racing BIND_HOST timeout (~80ms) against BIND_JOINER arrival + duplicate host bind
                for i in range(20):
                    chan = secrets.token_bytes(32)
                    host_nonce = secrets.token_bytes(16)
                    dup_nonce = secrets.token_bytes(16)
                    join_nonce = secrets.token_bytes(16)
                    delay_s = 0.072 + (i % 5) * 0.004

                    def run_host() -> None:
                        try:
                            with socket.create_connection(("127.0.0.1", port), timeout=2) as sh:
                                sh.settimeout(1.0)
                                sh.sendall(_drl3_pack(1, 0, chan + host_nonce))
                                sh.recv(64)
                        except OSError:
                            return

                    def run_dup_host() -> None:
                        try:
                            time.sleep(0.01)
                            with socket.create_connection(("127.0.0.1", port), timeout=2) as sd:
                                sd.settimeout(1.0)
                                sd.sendall(_drl3_pack(1, 0, chan + dup_nonce))
                                sd.recv(64)
                        except OSError:
                            return

                    def run_joiner() -> None:
                        try:
                            time.sleep(delay_s)
                            with socket.create_connection(("127.0.0.1", port), timeout=2) as sj:
                                sj.settimeout(1.0)
                                sj.sendall(_drl3_pack(2, 0, chan + join_nonce))
                                sj.recv(64)
                        except OSError:
                            return

                    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
                        futs = [ex.submit(run_host), ex.submit(run_dup_host), ex.submit(run_joiner)]
                        for f in futs:
                            f.result(timeout=5)
                    self.assertIsNone(proc.poll(), f"Relay exited/crashed during race round {i}")

                # Relay must still serve a clean BIND_HOST + BIND_JOINER + DATA transfer afterward
                chan_ok = secrets.token_bytes(32)
                hn_ok = secrets.token_bytes(16)
                jn_ok = secrets.token_bytes(16)
                with socket.create_connection(("127.0.0.1", port), timeout=3) as sh_ok, \
                        socket.create_connection(("127.0.0.1", port), timeout=3) as sj_ok:
                    sh_ok.settimeout(3)
                    sj_ok.settimeout(3)
                    sh_ok.sendall(_drl3_pack(1, 0, chan_ok + hn_ok))
                    sj_ok.sendall(_drl3_pack(2, 0, chan_ok + jn_ok))
                    op_h, _, _ = _drl3_recv(sh_ok)
                    op_j, _, _ = _drl3_recv(sj_ok)
                    self.assertEqual((op_h, op_j), (3, 3))
                    sj_ok.sendall(_drl3_pack(4, 1, b"post-race-ok"))
                    sj_ok.sendall(_drl3_pack(7, 2, b""))
                    op_d, seq_d, body_d = _drl3_recv(sh_ok)
                    self.assertEqual((op_d, seq_d, body_d), (4, 1, b"post-race-ok"))
                    op_e, seq_e, _ = _drl3_recv(sh_ok)
                    self.assertEqual((op_e, seq_e), (7, 2))
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=5)
                if proc.stdout is not None:
                    proc.stdout.close()
                if proc.stderr is not None:
                    proc.stderr.close()

#!/usr/bin/env python3
"""Kirim pesan ke pemilik proyek lewat Telegram dan (opsional) tunggu balasannya.

Pakai:
  python3 tools/tanya_telegram.py "pertanyaan" [--tunggu MENIT] [--kirim-saja]

Konfigurasi (JANGAN taruh di repo):
  TELEGRAM_BOT_TOKEN dan TELEGRAM_CHAT_ID, dari variabel lingkungan atau dari
  file ~/.config/utomo-telegram.env berisi baris KEY=VALUE.

Kode keluar:
  0  balasan diterima (dicetak ke stdout) atau --kirim-saja berhasil
  1  galat konfigurasi atau jaringan
  2  waktu tunggu habis tanpa balasan

Hanya balasan dari TELEGRAM_CHAT_ID yang diterima; pesan dari chat lain diabaikan.
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

CONFIG_FILE = os.path.expanduser("~/.config/utomo-telegram.env")
API_BASE = os.environ.get("TELEGRAM_API_BASE", "https://api.telegram.org")
MAX_LEN = 3500


def muat_konfigurasi():
    cfg = {k: os.environ.get(k, "") for k in ("TELEGRAM_BOT_TOKEN", "TELEGRAM_CHAT_ID")}
    if os.path.exists(CONFIG_FILE):
        with open(CONFIG_FILE, encoding="utf-8") as f:
            for baris in f:
                baris = baris.strip()
                if not baris or baris.startswith("#") or "=" not in baris:
                    continue
                k, v = baris.split("=", 1)
                k, v = k.strip(), v.strip().strip('"').strip("'")
                if k in cfg and not cfg[k]:
                    cfg[k] = v
    return cfg


def galat(pesan, token=""):
    if token:
        pesan = pesan.replace(token, "***")
    print(f"GALAT: {pesan}", file=sys.stderr)
    sys.exit(1)


def panggil(token, metode, params, timeout=30):
    url = f"{API_BASE}/bot{token}/{metode}"
    data = urllib.parse.urlencode(params).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data), timeout=timeout) as r:
            hasil = json.load(r)
    except urllib.error.HTTPError as e:
        galat(f"Telegram membalas HTTP {e.code} untuk {metode}", token)
    except Exception as e:  # jaringan, DNS, timeout
        galat(f"{type(e).__name__} saat memanggil {metode}", token)
    if not hasil.get("ok"):
        galat(f"Telegram menolak {metode}: {hasil.get('description', '?')}", token)
    return hasil["result"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pesan")
    ap.add_argument("--tunggu", type=float, default=30, help="menit menunggu balasan (default 30)")
    ap.add_argument("--kirim-saja", action="store_true", help="kirim tanpa menunggu balasan")
    a = ap.parse_args()

    cfg = muat_konfigurasi()
    token, chat = cfg["TELEGRAM_BOT_TOKEN"], cfg["TELEGRAM_CHAT_ID"]
    if not token or not chat:
        galat("TELEGRAM_BOT_TOKEN/TELEGRAM_CHAT_ID belum diatur (env atau ~/.config/utomo-telegram.env)")

    offset = 0
    if not a.kirim_saja:
        # Abaikan semua pesan lama: mulai dari pembaruan terakhir yang sudah ada.
        lama = panggil(token, "getUpdates", {"offset": -1, "timeout": 0})
        if lama:
            offset = lama[-1]["update_id"] + 1

    panggil(token, "sendMessage", {"chat_id": chat, "text": a.pesan[:MAX_LEN]})
    if a.kirim_saja:
        return 0

    batas = time.time() + a.tunggu * 60
    while time.time() < batas:
        sisa = int(batas - time.time())
        for u in panggil(token, "getUpdates",
                         {"offset": offset, "timeout": min(30, max(1, sisa))}, timeout=45):
            offset = u["update_id"] + 1
            msg = u.get("message") or {}
            if str((msg.get("chat") or {}).get("id")) == str(chat) and msg.get("text"):
                panggil(token, "getUpdates", {"offset": offset, "timeout": 0})  # tandai terbaca
                print(msg["text"])
                return 0
    print("WAKTU HABIS: belum ada balasan", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())

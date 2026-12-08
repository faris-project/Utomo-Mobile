#!/usr/bin/env python3
"""Hook Claude Code: tulis satu baris JSON per kejadian agen ke log lokal.

Tidak memanggil model, jadi tidak memakai token. Tidak pernah menggagalkan
perintah: semua galat ditelan dan keluar dengan kode 0.
"""
import json, os, sys, time

LOG = os.path.expanduser("~/.cache/utomo-agen/events.jsonl")
MAKS_BYTE = 2_000_000  # shortcut: pangkas sederhana, ganti rotasi bila log perlu arsip


def ringkas(nama, masuk):
    if not isinstance(masuk, dict):
        return ""
    for k in ("file_path", "path", "pattern", "url", "query", "description"):
        if masuk.get(k):
            return str(masuk[k])[:90]
    cmd = masuk.get("command")
    return str(cmd).split("\n")[0][:70] if cmd else ""


def main():
    d = json.load(sys.stdin)
    ev = d.get("hook_event_name", "")
    baris = {
        "t": round(time.time(), 2),
        "ev": ev,
        "sesi": (d.get("session_id") or "")[:8],
        "agen": d.get("agent_id") or "utama",
        "jenis": d.get("agent_type") or ("utama" if not d.get("agent_id") else "agen"),
        "alat": d.get("tool_name", ""),
        "info": ringkas(d.get("tool_name", ""), d.get("tool_input")),
    }
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    if os.path.exists(LOG) and os.path.getsize(LOG) > MAKS_BYTE:
        with open(LOG, "rb") as f:
            sisa = f.read().splitlines()[-1500:]
        with open(LOG, "wb") as f:
            f.write(b"\n".join(sisa) + b"\n")
    with open(LOG, "a") as f:
        f.write(json.dumps(baris, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)

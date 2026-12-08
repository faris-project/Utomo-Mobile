#!/usr/bin/env python3
"""Dasbor live proses kerja agen. Jalankan: python3 tools/dasbor_agen.py
Buka http://localhost:8765. Hanya membaca log dari tools/catat_agen.py.
"""
import json, os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = os.path.expanduser("~/.cache/utomo-agen/events.jsonl")
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765

HALAMAN = """<!doctype html><html lang="id"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Agen Utomo Mobile</title>
<style>
:root{--bg:#f6f7f9;--kartu:#fff;--teks:#1b2430;--redup:#5d6b7c;--garis:#dde2e8;--jalan:#0b7a4b;--selesai:#5d6b7c;--aksen:#1f5fbf}
@media(prefers-color-scheme:dark){:root{--bg:#12161b;--kartu:#1b2128;--teks:#e8edf2;--redup:#9aa7b5;--garis:#2c3540;--jalan:#4cc38a;--selesai:#9aa7b5;--aksen:#6aa3f5}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--teks);font:15px/1.45 system-ui,sans-serif}
header{display:flex;gap:12px;align-items:baseline;padding:16px 20px;border-bottom:1px solid var(--garis)}
h1{font-size:18px;margin:0}#koneksi{color:var(--redup);font-size:13px}
main{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:14px;padding:16px 20px}
.k{background:var(--kartu);border:1px solid var(--garis);border-radius:10px;padding:14px;min-width:0}
.k.jalan{border-left:4px solid var(--jalan)}.k.selesai{border-left:4px solid var(--selesai);opacity:.85}
.nama{display:flex;justify-content:space-between;gap:8px;font-weight:600}
.st{font-size:12px;font-weight:600;padding:2px 8px;border-radius:99px;border:1px solid currentColor;white-space:nowrap}
.jalan .st{color:var(--jalan)}.selesai .st{color:var(--selesai)}
.meta{color:var(--redup);font-size:13px;margin:4px 0 8px}
.skrg{font-size:14px;margin-bottom:8px;overflow-wrap:anywhere}
ul{list-style:none;margin:0;padding:0;font-size:13px;color:var(--redup)}
li{padding:2px 0;overflow-wrap:anywhere;border-top:1px dashed var(--garis)}
li b{color:var(--aksen);font-weight:600}
.kosong{padding:40px 20px;color:var(--redup)}
</style>
<header><h1>Agen Utomo Mobile</h1><span id=koneksi>menyambung…</span></header>
<main id=isi><div class=kosong>Belum ada aktivitas agen.</div></main>
<script>
const A={};let tampil=false;
function terapkan(e){
  const id=e.agen;
  const a=A[id]||(A[id]={id,jenis:e.jenis,mulai:e.t,akhir:null,jalan:true,n:0,skrg:"",riwayat:[]});
  if(e.jenis&&e.jenis!=="agen")a.jenis=e.jenis;
  if(e.ev==="SubagentStart"){a.jalan=true;a.mulai=e.t;a.akhir=null}
  else if(e.ev==="SubagentStop"){a.jalan=false;a.akhir=e.t;a.skrg="selesai"}
  else if(e.ev==="PreToolUse"){a.n++;a.skrg=e.alat+(e.info?" · "+e.info:"");a.jalan=id==="utama"?true:a.jalan;
    a.riwayat.unshift({t:e.t,alat:e.alat,info:e.info});a.riwayat.length=Math.min(a.riwayat.length,7)}
  a.terakhir=e.t;
}
function dur(s){s=Math.max(0,Math.round(s));return s<60?s+" dtk":Math.floor(s/60)+" mnt "+(s%60)+" dtk"}
function gambar(){
  const daftar=Object.values(A).sort((x,y)=>(y.jalan-x.jalan)||(y.terakhir-x.terakhir));
  if(!daftar.length)return;
  const sekarang=Date.now()/1000;
  isi.innerHTML=daftar.map(a=>{
    const lama=dur((a.akhir||sekarang)-a.mulai);
    const nama=a.id==="utama"?"Sesi utama":a.jenis;
    return `<section class="k ${a.jalan?"jalan":"selesai"}"><div class=nama><span>${esc(nama)}</span><span class=st>${a.jalan?"Bekerja":"Selesai"}</span></div>
    <div class=meta>${lama} · ${a.n} aksi alat${a.id!=="utama"?" · "+esc(a.id.slice(0,6)):""}</div>
    <div class=skrg>${esc(a.skrg||"menunggu")}</div>
    <ul>${a.riwayat.slice(1).map(r=>`<li><b>${esc(r.alat)}</b> ${esc(r.info)}</li>`).join("")}</ul></section>`}).join("");
}
function esc(s){return String(s).replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]))}
const es=new EventSource("/stream");
es.onopen=()=>koneksi.textContent="live";
es.onerror=()=>koneksi.textContent="terputus, mencoba lagi…";
es.onmessage=m=>{terapkan(JSON.parse(m.data));gambar()};
setInterval(gambar,1000);
</script></html>"""


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        if self.path.split("?")[0] == "/stream":
            return self.stream()
        b = HALAMAN.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def stream(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        pos = 0
        # Putar ulang 30 menit terakhir supaya halaman yang baru dibuka langsung terisi.
        batas = time.time() - 1800
        try:
            while True:
                if os.path.exists(LOG):
                    with open(LOG, "rb") as f:
                        if os.path.getsize(LOG) < pos:
                            pos = 0
                        f.seek(pos)
                        data = f.read()
                        pos = f.tell()
                    for b in data.splitlines():
                        try:
                            e = json.loads(b)
                        except ValueError:
                            continue
                        if e.get("t", 0) >= batas:
                            self.wfile.write(b"data: " + b + b"\n\n")
                    self.wfile.flush()
                else:
                    self.wfile.write(b": menunggu\n\n")
                    self.wfile.flush()
                batas = 0
                time.sleep(0.5)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    print(f"Dasbor agen: http://localhost:{PORT}  (log: {LOG})")
    ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()

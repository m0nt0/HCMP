"""Every /api/imphc response is English whatever the browser's Accept-Language (doc/plan.md 15.16 item 1).
Usage: IMPHC_BASE=http://localhost:52796/api/imphc python3 -I tests/api/lang_test.py
Needs a mirror member for the /mirror/monitor check (skipped when the node is not in a mirror)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

bad = []
IT = ("Primario", "Attivo", "Sconosciuto", "Giù", "Rilevati", "ERRORE", "non esiste")  # Italian markers
DE = ("Primär", "Aktiv", "Unbekannt", "Heruntergefahren", "FEHLER", "existiert nicht")


def probe(label, method, path, body=None):
    for lang in ("it-IT", "de-DE", "fr-FR"):
        c, r = call(method, path, body, headers={"Accept-Language": lang})
        txt = r if isinstance(r, str) else __import__("json").dumps(r, ensure_ascii=False)
        hit = [w for w in IT + DE if w in txt]
        ok = c in (200, 400, 404) and not hit
        print(("PASS " if ok else "FAIL ") + "%s [%s]" % (label, lang) + ("" if ok else " -> %s %s" % (hit, txt[:200])))
        if not ok:
            bad.append(label)
    return txt


c, m = call("GET", "/mirror/monitor")
if m.get("isMember"):
    probe("mirror monitor", "GET", "/mirror/monitor")
probe("delete unknown user (status text)", "DELETE", "/users/NOSUCHUSER_ZT")
probe("delete unknown role (status text)", "DELETE", "/roles/NOSUCHROLE_ZT")
probe("get unknown task", "GET", "/tasks/99999999")
probe("audit events", "GET", "/audit/events")
probe("mirror status", "GET", "/mirror/status")
print("PASS lang" if not bad else "FAIL lang: %s" % bad)
sys.exit(1 if bad else 0)

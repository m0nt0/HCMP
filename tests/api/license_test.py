"""GET /license/features per edition (expectation selected from `community`; facts verified live 2026-11-22).
Usage: [IMPHC_BASE=http://localhost:52790/api/imphc] python3 -I tests/api/license_test.py"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from api import call

code, r = call("GET", "/license/features")
assert code == 200 and isinstance(r, dict), (code, r)
f = r["features"]
if r["community"]:
    want = dict(mirror=False, ecp=False, sharding=False, fhir=False)
else:
    want = dict(mirror=True, ecp=True, sharding=True, integratedML=True, interoperability=True, fhir=True)
bad = {k: (f.get(k), v) for k, v in want.items() if f.get(k) is not v}
assert all(isinstance(v, bool) for v in f.values()), f
assert isinstance(r["valid"], bool) and "expirationDate" in r and "product" in r, r
assert not bad, "feature mismatch (got, want): %s" % bad
print("PASS license/features (%s): %s" % ("community" if r["community"] else "licensed", r["product"]))

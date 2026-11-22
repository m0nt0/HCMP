"""M5 self-install tests: install IMPHC from a source node onto a bare target through the target's Atelier API.
Usage: python3 -I tests/api/install_test.py
Lab (see doc/plan.md 15.11): source imphc-m5a (host :52792, IMPHC installed), target imphc-m5b (host :52793,
inside the docker network http://imphc-m5b-gw). The test resets the target with `docker exec` (removes IMPHC,
creates a %Developer-only user, toggles the /api/atelier web app). Env: IMPHC_BASE (source API), IMPHC_TARGET_URL
(target as seen from the source), IMPHC_TARGET_HOST (target as seen from here), IMPHC_TARGET_CONTAINER."""
import os, re, subprocess, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import api

api.BASE = os.environ.get("IMPHC_BASE", "http://localhost:52792/api/imphc")
TARGET = os.environ.get("IMPHC_TARGET_URL", "http://imphc-m5b-gw")
HOST = os.environ.get("IMPHC_TARGET_HOST", "http://localhost:52793")
CONT = os.environ.get("IMPHC_TARGET_CONTAINER", "imphc-m5b")
HERE = os.path.dirname(os.path.abspath(__file__))
results = []


def check(label, cond, detail=""):
    results.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else "  -> " + str(detail)[:400]))


def iris(code):
    subprocess.run(["docker", "exec", "-i", CONT, "iris", "session", "iris", "-U", "%SYS"],
                   input=code + "\nhalt\n", text=True, capture_output=True, check=True)


def body(user="_SYSTEM", pw="sys"):
    return {"baseUrl": TARGET, "user": user, "password": pw}


def get(path):
    try:
        with urllib.request.urlopen(HOST + path, timeout=30) as r:
            return r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.headers, b""


# reset: no IMPHC on the target, a %Developer-only user
iris('do ##class(Security.Applications).Delete("/imphc") do ##class(Security.Applications).Delete("/api/imphc") '
     'do $SYSTEM.OBJ.DeletePackage("IMPHC") do ##class(Security.Users).Delete("m5dev") '
     'write ##class(Security.Users).Create("m5dev","%Developer","sys")')

c, r = api.call("POST", "/install/probe", body())
check("probe: target reachable, Atelier on, IMPHC not installed",
      c == 200 and r["info"]["atelier"] == 1 and r["info"]["installed"] == 0, (c, r))

c, r = api.call("POST", "/install/remote", body(pw="wrong-secret-pw"))
check("wrong password -> clean 400 error", c == 400 and "Authentication failed" in r.get("error", ""), (c, r))
check("password never echoed", "wrong-secret-pw" not in str(r))

c, r = api.call("POST", "/install/remote", body("m5dev"))
check("%Developer-only user -> privilege error", c == 400 and "Missing privileges" in r.get("error", ""), (c, r))

iris('set p("Enabled")=0 write ##class(Security.Applications).Modify("/api/atelier",.p)')
try:
    c, r = api.call("POST", "/install/remote", body())
    check("Atelier disabled -> 'install manually' error", c == 400 and "install IMPHC manually" in r.get("error", ""), (c, r))
finally:
    iris('set p("Enabled")=1 write ##class(Security.Applications).Modify("/api/atelier",.p)')

c, r = api.call("POST", "/install/remote", body())
check("install succeeds with step log", c == 200 and any("is up on" in l for l in r.get("log", [])), (c, r))
check("log has upload/compile/setup steps",
      any(l.startswith("Compiled OK") for l in r.get("log", [])) and any(l.startswith("Registering") or "(projection)" in l for l in r.get("log", [])), r)  # 3c: Setup runs from the projection

c, r = api.call("POST", "/install/probe", body())
c2, h = api.call("GET", "/health")
check("probe: installed, version equals source", c == 200 and r["info"]["installed"] == 1 and r["info"]["version"] == h["imphcVersion"], (r, h))

for path in ("/imphc/", "/imphc/index.html"):
    st, hd, data = get(path)
    check("SPA " + path, st == 200 and b'id="root"' in data, st)
js = re.search(rb'src="(/imphc/assets/[^"]+\.js)"', get("/imphc/index.html")[2])
st, hd, data = get(js.group(1).decode()) if js else (0, {}, b"")
check("hashed JS asset: application/javascript + immutable cache",
      st == 200 and hd.get("Content-Type", "").startswith("application/javascript") and "immutable" in hd.get("Cache-Control", ""), (st, dict(hd)))

c, r = api.call("POST", "/install/remote", body())
check("re-install (upgrade) is idempotent", c == 200 and any("upgrading" in l for l in r.get("log", [])), (c, r))

p = subprocess.run([sys.executable, "-I", os.path.join(HERE, "crud_test.py")], capture_output=True, text=True,
                   env={**os.environ, "IMPHC_BASE": HOST + "/api/imphc"})
check("crud_test.py 48/48 on the installed target", "48/48 passed" in p.stdout, p.stdout[-300:])

print("%d/%d passed" % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)

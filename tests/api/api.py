"""Tiny HCMP REST client for smoke tests: python3 -I api.py METHOD PATH [json-body]"""
import base64, json, os, sys, urllib.request, urllib.error


BASE = os.environ.get("HCMP_BASE", "http://localhost:52773/api/hcmp")
AUTH = "Basic " + base64.b64encode(b"_SYSTEM:sys").decode()


def call(method, path, body=None, user=None, headers=None):
    """user = (name, password) to act as someone else than _SYSTEM; headers = extra request headers."""
    data = None if body is None else json.dumps(body).encode()
    auth = AUTH if user is None else "Basic " + base64.b64encode(("%s:%s" % user).encode()).decode()
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Authorization": auth, "Content-Type": "application/json", **(headers or {})})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read().decode("utf-8", "replace")
            code = r.status
    except urllib.error.HTTPError as e:
        raw, code = e.read().decode("utf-8", "replace"), e.code
    try:
        return code, json.loads(raw) if raw else None
    except ValueError:
        return code, raw


def drop_databases(container, prefix):
    """Delete every database whose directory starts with `prefix` inside `container`, the only safe way: remove it from the
    mirror if mirrored, dismount, SYS.Database:DeleteDatabase - then rm -rf a folder only if no IRIS.DAT is left in it.
    NEVER delete the files of a database IRIS still has (mounted, or mirrored and remounted read-only by the mirror): the
    write daemon dies on its next flush and the instance freezes (happened twice on the lab primary).
    Returns what had to be kept (still mounted/mirrored, or an IRIS.DAT still on disk)."""
    import subprocess
    script = ('set rs=##class(%ResultSet).%New("SYS.Database:List")\ndo rs.Execute("*")\nkill dirs\n'
              'while rs.Next() { set d=rs.Get("Directory") set:$e(d,1,' + str(len(prefix)) + ')="' + prefix + '" dirs(d)="" }\n'
              'set d="" for { set d=$o(dirs(d)) quit:d=""  set o=##class(SYS.Database).%OpenId(d) continue:\'$isobject(o)  '
              'if o.Mirrored { set sc=##class(SYS.Mirror).RemoveMirroredDatabase(d) write:\'sc "KEEP ",d," mirror: ",$system.Status.GetErrorText(sc),! continue:\'sc } '
              'set o=##class(SYS.Database).%OpenId(d) if o.Mounted { do o.Dismount() set o=##class(SYS.Database).%OpenId(d) } '
              'if o.Mounted||o.Mirrored { write "KEEP ",d," still mounted or mirrored",! continue } '
              'set sc=##class(SYS.Database).DeleteDatabase(d) write:\'sc "KEEP ",d," delete: ",$system.Status.GetErrorText(sc),! }\nhalt\n')
    out = subprocess.run(["docker", "exec", "-i", container, "iris", "session", "iris", "-U", "%SYS"], input=script,
                         capture_output=True, text=True).stdout
    keep = [x[5:] for x in out.splitlines() if x.startswith("KEEP ")]
    # folders matching the prefix with no IRIS.DAT left: leftovers (logs, empty dirs) only
    subprocess.run(["docker", "exec", container, "sh", "-c",
                    'for d in %s*; do [ -d "$d" ] || continue; [ -n "$(find "$d" -name IRIS.DAT)" ] || rm -rf "$d"; done' % prefix],
                   capture_output=True, text=True)
    left = subprocess.run(["docker", "exec", container, "sh", "-c", "find %s* -name IRIS.DAT 2>/dev/null" % prefix],
                          capture_output=True, text=True).stdout.split()
    return keep + [x for x in left if not any(x.startswith(k.split(" ")[0]) for k in keep)]


if __name__ == "__main__":
    m, p = sys.argv[1], sys.argv[2]
    b = json.loads(sys.argv[3]) if len(sys.argv) > 3 else None
    c, r = call(m, p, b)
    print(c, json.dumps(r, indent=1)[:4000] if not isinstance(r, str) else r[:2000])

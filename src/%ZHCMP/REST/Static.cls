/// Serves the built SPA (frontend/dist) from the "/hcmp" web application. The assets live in the
/// generated class %ZHCMP.Web.Assets (see scripts/gen-assets.py): a Manifest XData
/// ("path<TAB>content-type<TAB>xdata-name" per line) plus one base64 XData per file. Storing the SPA
/// in a class means the whole app is just classes, so it can be pushed to another node through the
/// Atelier REST API (%ZHCMP.Install.Remote). doc/plan.md §15.4 / §15.11.
Class %ZHCMP.REST.Static Extends %CSP.REST
{

Parameter HandleCorsRequest = 0;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/" Method="GET" Call="Serve"/>
<Route Url="/(.*)" Method="GET" Call="Serve"/>
</Routes>
}

ClassMethod Serve(path As %String = "") As %Status
{
    // shortcut: unknown paths fall back to index.html (SPA routing); fine because the SPA uses no 404s
    set:path="" path = "index.html"
    do ..Manifest(.manifest)
    if '$data(manifest(path)) {
        quit:path["." ..Fail("404 Not Found")
        set path = "index.html"
    }
    quit:'$data(manifest(path)) ..Fail("404 Not Found")
    set stream = ##class(%Dictionary.CompiledXData).%OpenId("%ZHCMP.Web.Assets||"_$list(manifest(path), 2))
    quit:'$isobject(stream) ..Fail("404 Not Found")
    set %response.ContentType = $list(manifest(path), 1)
    // hashed build output never changes; the shell (index.html) must always be revalidated
    do %response.SetHeader("Cache-Control", $select(path ["assets/": "public, max-age=31536000, immutable", 1: "no-cache"))
    // the SPA loads only its own files: no framing (clickjacking), no foreign scripts, no MIME sniffing
    do %response.SetHeader("Content-Security-Policy", "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'")
    do %response.SetHeader("X-Frame-Options", "DENY")
    do %response.SetHeader("X-Content-Type-Options", "nosniff")
    do %response.SetHeader("Referrer-Policy", "no-referrer")
    // bytes are written as-is (already UTF-8 for text types)
    set %response.CharSet = ""
    set data = stream.Data
    do data.Rewind()
    while 'data.AtEnd {
        set line = $zstrip(data.ReadLine(), "<>W")
        write:line'="" $system.Encryption.Base64Decode(line)
    }
    quit $$$OK
}

ClassMethod Fail(status As %String) As %Status [ Private ]
{
    set %response.Status = status
    set %response.ContentType = "text/plain"
    write "HCMP frontend asset not found (is %ZHCMP.Web.Assets deployed? run scripts/deploy-frontend.sh)"
    quit $$$OK
}

/// m(path) = $lb(contentType, xdataName); empty if the asset class is not installed.
ClassMethod Manifest(Output m) [ Private ]
{
    kill m
    set x = ##class(%Dictionary.CompiledXData).%OpenId("%ZHCMP.Web.Assets||Manifest")
    quit:'$isobject(x)
    set s = x.Data
    do s.Rewind()
    while 's.AtEnd {
        set l = $zstrip(s.ReadLine(), "<>W")
        set:l'="" m($piece(l, $char(9), 1)) = $listbuild($piece(l, $char(9), 2), $piece(l, $char(9), 3))
    }
}

}

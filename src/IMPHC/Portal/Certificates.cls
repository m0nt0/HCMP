/// Security → SSL/TLS Configs & X.509 Credentials, shared certificate/key file handling.
/// Per explicit product decision: every cert/key/CA file used anywhere in IMPHC lives in
/// <mgr>/certs/ (created on first use if missing) — a single, predictable location instead of
/// scattered paths. The UI only ever uploads a file here; it never lets the user type/browse an
/// arbitrary server-side path. Confirmed live the real portal's own X.509 "New Credential" dialog
/// calls %SYS.X509Credentials' LoadCertificate/LoadPrivateKey with a server-side file path — same
/// mechanism this class uses, just fed from an uploaded file instead of a path the user types.
Class IMPHC.Portal.Certificates Extends %RegisteredObject
{

ClassMethod CertsDirectory() As %String
{
    set dir = ##class(%File).NormalizeDirectory("certs", $SYSTEM.Util.ManagerDirectory())
    if '##class(%File).DirectoryExists(dir) {
        do ##class(%File).CreateDirectoryChain(dir)
    }
    quit dir
}

/// Files currently in <mgr>/certs, so the UI can show what's already available (e.g. a CA file
/// uploaded once and reused by several SSL configs) without re-uploading it.
ClassMethod List() As %DynamicArray
{
    set result = []
    set dir = ..CertsDirectory()
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%PrepareClassQuery("%File", "FileSet")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute(dir, "*", "Name", 0, 0)
    while rs.%Next() {
        if (rs.%Get("Type") '= "D") {
            set fullPath = rs.%Get("Name")
            do result.%Push({
                "name": (##class(%File).GetFilename(fullPath)),
                "path": (fullPath),
                "size": (rs.%Get("Size")),
                "dateModified": (rs.%Get("DateModified"))
            })
        }
    }
    quit result
}

/// Reads the uploaded multipart field "file", saves it into <mgr>/certs under its own filename
/// (overwriting if a file with that name already exists there — re-uploading a renewed cert under
/// the same name is the common case), and returns the full server path for the caller to store on
/// whatever record (SSLConfigs.CertificateFile, X509Credentials, etc).
ClassMethod Upload(Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set upload = %request.GetMimeData("file")
    if '$IsObject(upload) {
        set sc = $$$ERROR($$$GeneralError, "No file uploaded (expected multipart field 'file')")
        quit {}
    }
    set filename = ##class(%File).GetFilename(upload.FileName)
    if (filename = "") {
        set sc = $$$ERROR($$$GeneralError, "Uploaded file has no name")
        quit {}
    }
    set path = ..CertsDirectory() _ filename
    set outFile = ##class(%Stream.FileBinary).%New()
    set outFile.Filename = path
    do upload.Rewind()
    while 'upload.AtEnd {
        do outFile.Write(upload.Read(32000))
    }
    set sc = outFile.%Save()
    quit:$$$ISERR(sc) {}
    quit {"filename": (filename), "path": (path)}
}

/// Both paths must be files already in <mgr>/certs (i.e. came from Upload above). Confirmed live:
/// signing arbitrary data with the private key and verifying that signature against the
/// certificate's public key is a reliable match test without needing to parse ASN.1 fields by
/// hand — succeeds only when the certificate really contains the public half of that private key.
/// RSA only for now (covers the overwhelming majority of real-world certs); a non-RSA key reports
/// `error`, not a false "mismatch".
ClassMethod VerifyMatch(certPath As %String, keyPath As %String, keyPassword As %String = "") As %DynamicObject
{
    if (certPath = "") || (keyPath = "") {
        quit {"matches": $$$NULLOREF, "error": "Both a certificate and a private key are required to verify a match"}
    }
    set certStream = ##class(%Stream.FileCharacter).%New()
    do certStream.LinkToFile(certPath)
    set cert = certStream.Read(1000000)
    set keyStream = ##class(%Stream.FileCharacter).%New()
    do keyStream.LinkToFile(keyPath)
    set key = keyStream.Read(1000000)

    set data = "IMPHC certificate/key match check"
    set sig = $SYSTEM.Encryption.RSASHASign(256, data, key, keyPassword)
    if (sig = "") {
        quit {"matches": $$$NULLOREF, "error": ($SYSTEM.Encryption.RSASHA1GetLastError())}
    }
    set matches = $SYSTEM.Encryption.RSASHAVerify(256, data, sig, cert, "", "")
    quit {"matches": (matches)}
}

}

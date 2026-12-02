/// Security → X.509 Credentials. Backed by %SYS.X509Credentials. Create loads an uploaded
/// certificate (and optional private key) straight from <mgr>/certs — confirmed live this is
/// exactly what the real portal's own "New Credential" dialog does under the hood
/// (LoadCertificate/LoadPrivateKey take a server-side file path; there's no lower-level Create
/// class method, %New()+Load*()+%Save() is the real mechanism). When both a cert and a key are
/// given, verifies they're a matching pair (%ZHCMP.Portal.Certificates:VerifyMatch) before saving —
/// per product decision, a definite mismatch blocks the save.
Class %ZHCMP.Portal.X509Credentials Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Alias,SubjectDN,IssuerDN,ValidityNotAfter,HasPrivateKey FROM %SYS.X509Credentials ORDER BY Alias")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "alias": (rs.%Get("Alias")),
            "subjectDN": (rs.%Get("SubjectDN")),
            "issuerDN": (rs.%Get("IssuerDN")),
            "validityNotAfter": (rs.%Get("ValidityNotAfter")),
            "hasPrivateKey": (rs.%Get("HasPrivateKey"))
        })
    }
    quit result
}

ClassMethod Get(alias As %String, Output sc As %Status) As %DynamicObject
{
    set credential = ##class(%SYS.X509Credentials).GetByAlias(alias, "")
    if credential = "" {
        set sc = $$$ERROR($$$GeneralError, "Credential not found")
        quit {}
    }
    set sc = ##class(%SYS.X509Credentials).GetProperties(credential, .props)
    quit:$$$ISERR(sc) {}
    kill props("Certificate"), props("PrivateKey"), props("PrivateKeyExport"), props("PrivateKeyPassword"), props("PrivateKeyPasswordExport")
    if $D(props("SubjectKeyIdentifier")) set props("SubjectKeyIdentifier") = $SYSTEM.Encryption.ToHex(props("SubjectKeyIdentifier"))
    if $D(props("Thumbprint")) set props("Thumbprint") = $SYSTEM.Encryption.ToHex(props("Thumbprint"))
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set alias = payload.Alias
    set certPath = payload.CertificatePath
    set keyPath = payload.PrivateKeyPath
    set keyPassword = payload.PrivateKeyPassword

    if (alias = "") || (certPath = "") {
        set sc = $$$ERROR($$$GeneralError, "An alias and a certificate file are required")
        quit {}
    }

    if (keyPath '= "") {
        set matchResult = ##class(%ZHCMP.Portal.Certificates).VerifyMatch(certPath, keyPath, keyPassword)
        if (matchResult.matches '= "") && ('matchResult.matches) {
            set sc = $$$ERROR($$$GeneralError, "The private key does not match the certificate — check you uploaded the right pair")
            quit {}
        }
    }

    set credential = ##class(%SYS.X509Credentials).%New()
    set credential.Alias = alias
    set sc = credential.LoadCertificate(certPath)
    if $$$ISERR(sc) quit {}

    if (keyPath '= "") {
        set sc = credential.LoadPrivateKey(keyPath)
        if $$$ISERR(sc) quit {}
        set credential.PrivateKeyType = $S(payload.PrivateKeyType '= "": payload.PrivateKeyType, 1: "RSA")
        set credential.PrivateKeyPassword = keyPassword
    }
    set credential.OwnerList = payload.OwnerList
    set credential.PeerNames = payload.PeerNames
    set credential.CAFile = payload.CAFile

    set sc = credential.%Save()
    quit:$$$ISERR(sc) {}
    quit {"alias": (alias), "ok": 1}
}

ClassMethod Modify(alias As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Alias")
    set sc = ##class(%SYS.X509Credentials).Modify(alias, .props)
    quit {"alias": (alias), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(alias As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(%SYS.X509Credentials).Delete(alias)
    quit {"alias": (alias), "ok": ($$$ISOK(sc))}
}

}

/// Security → SSL/TLS Configurations. Backed by Security.SSLConfigs. CertificateFile/
/// PrivateKeyFile/CAFile are plain server-side path strings on this record — the frontend only
/// ever fills them from %ZHCMP.Portal.Certificates:Upload (a file that's now sitting in <mgr>/certs),
/// never a typed-in path. When both a cert and a key file are set, Create/Modify verify they're a
/// matching pair before saving, same check and same reasoning as X.509 Credentials.
Class %ZHCMP.Portal.SSLConfigs Extends %RegisteredObject
{

ClassMethod CheckKeyMatch(payload As %DynamicObject, Output sc As %Status) As %Boolean
{
    set sc = $$$OK
    set certPath = payload.CertificateFile
    set keyPath = payload.PrivateKeyFile
    if (certPath = "") || (keyPath = "") quit 1
    set result = ##class(%ZHCMP.Portal.Certificates).VerifyMatch(certPath, keyPath, payload.PrivateKeyPassword)
    if (result.matches '= "") && ('result.matches) {
        set sc = $$$ERROR($$$GeneralError, "The private key file does not match the certificate file — check you uploaded the right pair")
        quit 0
    }
    quit 1
}

ClassMethod List() As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Security.SSLConfigs", "List")
    quit:$$$ISERR(sc) result
    set resultset = statement.%Execute()
    while resultset.%Next() {
        do result.%Push({
            "name": (resultset.%Get("Name")),
            "description": (resultset.%Get("Description")),
            "enabled": (resultset.%Get("Enabled")),
            "type": (resultset.%Get("Type"))
        })
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.SSLConfigs).Get(name, .props)
    quit:$$$ISERR(sc) {}
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set name = payload.Name
    if '..CheckKeyMatch(payload, .sc) quit {"name": (name), "ok": 0}
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ##class(Security.SSLConfigs).Create(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    if '..CheckKeyMatch(payload, .sc) quit {"name": (name), "ok": 0}
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("Name")
    set sc = ##class(Security.SSLConfigs).Modify(name, .props)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set sc = ##class(Security.SSLConfigs).Delete(name)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}

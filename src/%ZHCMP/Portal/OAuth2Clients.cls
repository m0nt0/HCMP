/// Security → OAuth 2.0/OpenID Connect (client role — this instance acting as a client of some
/// other authorization server). Backed by OAuth2.Client. Covers the core scalar settings
/// (credentials, endpoints, algorithms); the nested Metadata/RedirectionEndpoint/ServerDefinition
/// sub-objects the real portal edits via their own wizard panels are left for a follow-up pass.
/// No Create here: confirmed live that OAuth2.Client requires a ServerDefinition (a whole other
/// configured object — the real portal makes you set up a Server Definition first) plus ClientType/
/// SSLConfiguration up front — a multi-step wizard, not a flat form save. View/edit/delete existing
/// clients only, same reasoning as X.509 Credentials.
Class %ZHCMP.Portal.OAuth2Clients Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT ApplicationName,ClientId,ClientType,Enabled,Description FROM OAuth2.Client ORDER BY ApplicationName")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "applicationName": (rs.%Get("ApplicationName")),
            "clientId": (rs.%Get("ClientId")),
            "clientType": (rs.%Get("ClientType")),
            "enabled": (rs.%Get("Enabled")),
            "description": (rs.%Get("Description"))
        })
    }
    quit result
}

ClassMethod Get(applicationName As %String, Output sc As %Status) As %DynamicObject
{
    set client = ##class(OAuth2.Client).Open(applicationName, .sc)
    quit:$$$ISERR(sc) {}
    set props("ApplicationName") = client.ApplicationName
    set props("ClientId") = client.ClientId
    set props("ClientType") = client.ClientType
    set props("AuthenticationType") = client.AuthenticationType
    set props("Enabled") = client.Enabled
    set props("Description") = client.Description
    set props("DefaultScope") = client.DefaultScope
    set props("IssuerEndpoint") = client.IssuerEndpoint
    set props("SSLConfiguration") = client.SSLConfiguration
    set props("SigningAlgorithm") = client.SigningAlgorithm
    quit ##class(%ZHCMP.Util.Json).ArrayToObject(.props)
}

ClassMethod Modify(applicationName As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    do ##class(%ZHCMP.Util.Json).ObjectToArray(payload, .props)
    kill props("ApplicationName")
    set sc = ##class(OAuth2.Client).Modify(applicationName, .props)
    quit {"applicationName": (applicationName), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(applicationName As %String, Output sc As %Status) As %DynamicObject
{
    set client = ##class(OAuth2.Client).Open(applicationName, .sc)
    if $$$ISERR(sc) { quit {"applicationName": (applicationName), "ok": 0} }
    set sc = ##class(OAuth2.Client).DeleteId(client.%Id())
    quit {"applicationName": (applicationName), "ok": ($$$ISOK(sc))}
}

}

/// System Administration → Security → Managed File Transfer Connections (portal MFT.Connection /
/// MFT.ConnectionList). Same calls as those pages (confirmed live by reading their SaveData/
/// DeleteItem): a connection is a %SYS.MFT.Connection.<Service> object (Box|Dropbox|Kiteworks) plus
/// the OAuth2.Client its ApplicationName points at, created through the service class's
/// CreateClient. Secrets are write-only: ClientSecret is never returned, and a blank clientSecret on
/// edit keeps the stored one. "Get/Revoke Access Token" (an interactive OAuth2 browser flow against
/// the real provider) is not covered.
Class %ZHCMP.Portal.MFT Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set rs = ##class(%ResultSet).%New("%SYS.MFT.Connection.Base:List")
    quit:'$ISOBJECT(rs) result
    // Confirmed live: Execute takes no arguments (the portal's "*" parameter is just its table filter,
    // passing it here raises <PARAMETER>). Columns: Name, Service, IsAuthorized.
    if $$$ISOK(rs.Execute()) {
        while rs.Next() {
            do result.%Push({"name": (rs.GetDataByName("Name")), "service": (rs.GetDataByName("Service")), "authorized": (rs.GetDataByName("IsAuthorized"))})
        }
    }
    quit result
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set conn = ##class(%SYS.MFT.Connection.Base).Open(name, .sc)
    quit:'$ISOBJECT(conn) {}
    set result = {"name": (conn.Name), "service": (conn.Service), "sslConfiguration": (conn.SSLConfiguration),
        "username": (conn.Username), "url": (conn.URL), "applicationName": (conn.ApplicationName),
        "clientSecretSet": 0}
    if conn.ApplicationName '= "" {
        set client = ##class(OAuth2.Client).Open(conn.ApplicationName)
        if $ISOBJECT(client) {
            do result.%Set("clientId", client.ClientId)
            do result.%Set("clientSecretSet", client.ClientSecret '= "", "boolean")
            do result.%Set("useSSL", +client.RedirectionEndpoint.UseSSL, "boolean")
            do result.%Set("addr", client.RedirectionEndpoint.Host)
            do result.%Set("port", client.RedirectionEndpoint.Port)
            do result.%Set("prefix", client.RedirectionEndpoint.Prefix)
        }
    }
    quit result
}

/// payload: name, service (Box|Dropbox|Kiteworks), sslConfiguration, username, url, applicationName
/// (defaults to name), clientId, clientSecret, useSSL, addr, port, prefix. Mirrors the portal's
/// SaveData: the OAuth2 client is (re)created whenever its settings differ from the stored one.
ClassMethod Save(payload As %DynamicObject, create As %Boolean, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set name = payload.name
    if 'create && (payload.service = "") && (name '= "") {
        // edit forms don't resend the (immutable) service
        set stored = ##class(%SYS.MFT.Connection.Base).Open(name)
        if $ISOBJECT(stored) set payload.service = stored.Service
    }
    if (name = "") || ($LISTFIND($LISTFROMSTRING("Box,Dropbox,Kiteworks"), payload.service) = 0) {
        set sc = $$$ERROR($$$GeneralError, "name and service (Box, Dropbox or Kiteworks) are required")
        quit {"name": (name), "ok": 0}
    }
    set class = "%SYS.MFT.Connection." _ payload.service
    set exists = $CLASSMETHOD(class, "%ExistsId", name)
    if create && exists {
        set sc = $$$ERROR($$$GeneralError, "Connection "_name_" already exists")
        quit {"name": (name), "ok": 0}
    }
    if 'create && 'exists {
        set sc = $$$ERROR($$$GeneralError, "Connection "_name_" not found (or is not a "_payload.service_" connection)")
        quit {"name": (name), "ok": 0}
    }
    set conn = $S(exists: $CLASSMETHOD(class, "Open", name, .sc), 1: $CLASSMETHOD(class, "%New"))
    quit:$$$ISERR(sc) {"name": (name), "ok": 0}
    set oldApp = conn.ApplicationName
    set conn.Name = name, conn.Service = payload.service, conn.SSLConfiguration = payload.sslConfiguration
    set conn.Username = payload.username, conn.URL = payload.url

    set app = payload.applicationName
    if app = "" set app = $S(oldApp '= "": oldApp, 1: name)
    set secret = payload.clientSecret
    set old = $S(oldApp '= "": ##class(OAuth2.Client).Open(oldApp), 1: "")
    if (secret = "") && $ISOBJECT(old) set secret = old.ClientSecret
    set url = payload.url
    if $EXTRACT(url, *) = "/" set $EXTRACT(url, *) = ""
    set sc = $CLASSMETHOD(class, "CreateClient", app, payload.sslConfiguration, payload.clientId, secret, url,
        payload.addr, payload.port, payload.prefix, $S(payload.useSSL = "": 1, 1: +payload.useSSL))
    if $$$ISOK(sc) {
        set conn.ApplicationName = app
        set sc = conn.%Save()
    }
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set conn = ##class(%SYS.MFT.Connection.Base).Open(name, .sc)
    quit:'$ISOBJECT(conn) {"name": (name), "ok": 0}
    set app = conn.ApplicationName
    kill conn
    set sc = ##class(%SYS.MFT.Connection.Base).DeleteId(name)
    // The portal leaves the OAuth2 client behind; this one is created by Save for the connection, so remove it too.
    if $$$ISOK(sc), app '= "", ##class(OAuth2.Client).%ExistsId(app) do ##class(OAuth2.Client).Delete(app)
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}

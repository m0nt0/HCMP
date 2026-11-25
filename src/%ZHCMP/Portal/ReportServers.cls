/// System Administration / Configuration → Report Servers (Zen Reports rendering back-ends).
/// Backed by %Report.ServerDefinition — confirmed live this is a plain %Persistent class with no
/// Create/Get/Modify convenience wrappers (unlike the Security.*/Config.* areas), so this uses
/// %New/%Save/%OpenId/%DeleteId directly, looked up by Name via SQL since the class doesn't use
/// Name as its ID.
Class %ZHCMP.Portal.ReportServers Extends %RegisteredObject
{

ClassMethod List() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Name,Host,Port,SSOEnabled FROM %Report.ServerDefinition ORDER BY Name")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "name": (rs.%Get("Name")),
            "host": (rs.%Get("Host")),
            "port": (rs.%Get("Port")),
            "ssoEnabled": (rs.%Get("SSOEnabled"))
        })
    }
    quit result
}

/// Zen Report render servers (%ZEN.Report.RenderServer, the stock portal's "Zen Report Render Servers"):
/// state = GetState(port, pingPort): 1 running, 0 stopped.
ClassMethod ZenList() As %DynamicArray
{
    set result = []
    set stmt = ##class(%SQL.Statement).%New()
    set sc = stmt.%Prepare("SELECT Name,Server,Port,PingPort FROM %ZEN_Report.RenderServer ORDER BY Name")
    quit:$$$ISERR(sc) result
    set rs = stmt.%Execute()
    while rs.%Next() {
        do result.%Push({
            "name": (rs.%Get("Name")),
            "server": (rs.%Get("Server")),
            "port": (rs.%Get("Port")),
            "pingPort": (rs.%Get("PingPort")),
            "running": (..ZenState(rs.%Get("Port"), rs.%Get("PingPort")))
        })
    }
    quit result
}

ClassMethod ZenState(port As %String, pingPort As %String) As %Boolean [ Private ]
{
    quit ''##class(%ZEN.Report.RenderServer).GetState(port, pingPort, 2)
}

/// action: "start" | "stop". Start/Stop return before the JVM has changed state, so wait briefly for the new state;
/// a start that does not come up reports the JVM's own output (e.g. missing FOP config file).
ClassMethod ZenControl(name As %String, action As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    set stmt = ##class(%SQL.Statement).%New()
    do stmt.%Prepare("SELECT Port,PingPort FROM %ZEN_Report.RenderServer WHERE Name = ?")
    set rs = stmt.%Execute(name)
    if 'rs.%Next() {
        set sc = $$$ERROR($$$GeneralError, "Render server not found")
        quit {"name": (name), "ok": 0}
    }
    set port = rs.%Get("Port"), ping = rs.%Get("PingPort"), want = (action = "start"), ret = ""
    if want {
        set sc = ##class(%ZEN.Report.RenderServer).Start(name, .prev, .ret)
    } else {
        set sc = ##class(%ZEN.Report.RenderServer).Stop(name)
    }
    if $$$ISOK(sc) {
        for i = 1:1:10 { quit:(..ZenState(port, ping) = want)  hang 0.5 }
        if ..ZenState(port, ping) '= want set sc = $$$ERROR($$$GeneralError, "Could not " _ action _ " " _ name _ $SELECT(ret '= "": ": " _ $EXTRACT(ret, *-299, *), 1: ""))
    }
    quit {"name": (name), "ok": ($$$ISOK(sc)), "running": (..ZenState(port, ping))}
}

ClassMethod byName(name As %String) As %Report.ServerDefinition [ Private ]
{
    set stmt = ##class(%SQL.Statement).%New()
    do stmt.%Prepare("SELECT %ID AS RowID FROM %Report.ServerDefinition WHERE Name = ?")
    set rs = stmt.%Execute(name)
    quit:'rs.%Next() $$$NULLOREF
    quit ##class(%Report.ServerDefinition).%OpenId(rs.%Get("RowID"))
}

ClassMethod Get(name As %String, Output sc As %Status) As %DynamicObject
{
    set obj = ..byName(name)
    if '$IsObject(obj) {
        set sc = $$$ERROR($$$GeneralError, "Report server not found")
        quit {}
    }
    set sc = $$$OK
    quit {"Name": (obj.Name), "Host": (obj.Host), "Port": (obj.Port), "SSOEnabled": (obj.SSOEnabled)}
}

ClassMethod Create(payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set obj = ##class(%Report.ServerDefinition).%New()
    set obj.Name = payload.Name
    set obj.Host = payload.Host
    set obj.Port = payload.Port
    set obj.SSOEnabled = payload.SSOEnabled
    set sc = obj.%Save()
    quit {"name": (payload.Name), "ok": ($$$ISOK(sc))}
}

ClassMethod Modify(name As %String, payload As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    set obj = ..byName(name)
    if '$IsObject(obj) {
        set sc = $$$ERROR($$$GeneralError, "Report server not found")
        quit {"name": (name), "ok": 0}
    }
    set obj.Host = payload.Host
    set obj.Port = payload.Port
    set obj.SSOEnabled = payload.SSOEnabled
    set sc = obj.%Save()
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

ClassMethod Delete(name As %String, Output sc As %Status) As %DynamicObject
{
    set obj = ..byName(name)
    if '$IsObject(obj) {
        set sc = $$$OK
        quit {"name": (name), "ok": 1}
    }
    set sc = ##class(%Report.ServerDefinition).%DeleteId(obj.%Id())
    quit {"name": (name), "ok": ($$$ISOK(sc))}
}

}

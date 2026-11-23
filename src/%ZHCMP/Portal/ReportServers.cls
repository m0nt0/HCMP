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

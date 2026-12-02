/// System Administration → Configuration → ECP Settings, the read-only connection status the stock portal shows
/// (%CSP.UI.Portal.ECP): the data servers this instance is an application server for (SYS.ECP:ServerList, with the
/// connection state) and the application servers connected to this instance as a data server (SYS.ECP:ClientList).
/// Changing a connection's state and the SSL authorized-connection lists are not built here.
Class %ZHCMP.Portal.ECP Extends %RegisteredObject
{

ClassMethod Status() As %DynamicObject
{
    set result = {"serviceEnabled": false, "dataServers": [], "appServers": []}
    if ##class(Security.Services).Get("%Service_ECP", .svc) do result.%Set("serviceEnabled", +$GET(svc("Enabled")), "boolean")
    set rs = ##class(%ResultSet).%New("SYS.ECP:ServerList")
    if $$$ISOK(rs.Execute()) {
        while rs.Next() { do result.dataServers.%Push({"name": (rs.GetData(1)), "host": (rs.GetData(2)), "status": (rs.GetData(3)), "address": (rs.GetData(4)), "port": (rs.GetData(5))}) }
    }
    set rs = ##class(%ResultSet).%New("SYS.ECP:ClientList")
    if $$$ISOK(rs.Execute()) {
        while rs.Next() { do result.appServers.%Push({"name": (rs.GetData(1)), "status": (rs.GetData(2)), "address": (rs.GetData(3)), "port": (rs.GetData(4))}) }
    }
    quit result
}

}

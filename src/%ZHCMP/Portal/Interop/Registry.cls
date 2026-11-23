/// Interoperability -> Service registry (Ens.ServiceRegistry.External.*), M18 phase 5: the external services (list, view, create,
/// edit, delete). The service key is Name + Domain + Version. Attributes are editable with the service; contacts, actions and
/// files are shown read-only. The public registry (Ens.ServiceRegistry.Public.*) is not covered. Errors containing "not found" -> 404.
Class %ZHCMP.Portal.Interop.Registry Extends %RegisteredObject
{

Parameter Stages = "Concept,Development,Test,Staging,Live,Deprecated,Defunct";

Parameter Styles = "Sync,Callback,RemoteDeposit,None";

ClassMethod Summary(s) As %DynamicObject [ Private ]
{
    quit {"id": (s.%Id()), "name": (s.Name), "domain": (s.Domain), "version": (s.Version), "stage": (s.Stage), "protocol": (s.Protocol), "endpoint": (s.Endpoint),
        "description": (s.Description), "lastModified": (##class(%ZHCMP.Portal.Interop.Util).Iso(s.LastModified))}
}

ClassMethod List(ns As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set rows = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM Ens_ServiceRegistry_External.Service ORDER BY ID")
    while rs.%Next() {
        set s = ##class(Ens.ServiceRegistry.External.Service).%OpenId(rs.%Get("ID"))
        do:$ISOBJECT(s) rows.%Push(..Summary(s))
    }
    quit {"rows": (rows), "stages": (..#Stages), "styles": (..#Styles)}
}

ClassMethod Get(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    set s = ..Open(id, .sc)
    quit:$$$ISERR(sc) {}
    quit ..Detail(s)
}

ClassMethod Open(id As %String, Output sc As %Status) As %RegisteredObject [ Private ]
{
    set sc = $$$OK
    set s = $SELECT(id = "": "", 1: ##class(Ens.ServiceRegistry.External.Service).%OpenId(id))
    if '$ISOBJECT(s) set sc = $$$ERROR($$$GeneralError, "Registry service not found: " _ id)
    quit s
}

ClassMethod Detail(s) As %DynamicObject [ Private ]
{
    set out = ..Summary(s)
    set out.responseStyle = s.ResponseStyle, out.topics = []
    for i = 1:1:s.Topics.Count() do out.topics.%Push(s.Topics.GetAt(i))
    set out.attributes = [], out.contacts = [], out.actions = [], out.files = []
    for i = 1:1:s.Attributes.Count() { set a = s.Attributes.GetAt(i) do out.attributes.%Push({"name": (a.Name), "value": (a.Value)}) }
    for i = 1:1:s.Contacts.Count() { set c = s.Contacts.GetAt(i) do out.contacts.%Push({"identity": (c.Identity), "type": (c.Type), "details": (c.Details), "businessPartner": (c.BusinessPartner)}) }
    for i = 1:1:s.Actions.Count() { set a = s.Actions.GetAt(i) do out.actions.%Push({"name": (a.Name), "verb": (a.Verb), "ref": (a.Ref), "description": (a.Description)}) }
    for i = 1:1:s.Files.Count() { set f = s.Files.GetAt(i) do out.files.%Push({"filename": (f.Filename), "mimeType": (f.MIMEType), "size": (f.FileSize)}) }
    quit out
}

/// id "" = create. body: name, domain, version, stage, description, endpoint, protocol, responseStyle, topics, attributes [{name, value}] (replaces the list).
ClassMethod Save(ns As %String, id As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if id = "" {
        set s = ##class(Ens.ServiceRegistry.External.Service).%New()
        set s.Name = $ZSTRIP(body.%Get("name"), "<>W"), s.Domain = $ZSTRIP(body.%Get("domain"), "<>W"), s.Version = $ZSTRIP(body.%Get("version"), "<>W")
        if (s.Name = "") || (s.Domain = "") || (s.Version = "") { set sc = $$$ERROR($$$GeneralError, "Name, domain and version are required") quit {} }
        if ##class(Ens.ServiceRegistry.External.API).ExistsService(s.Name, s.Domain, s.Version) { set sc = $$$ERROR($$$GeneralError, "Service " _ s.Name _ " / " _ s.Domain _ " / " _ s.Version _ " already exists") quit {} }
        set s.Stage = "Concept"
    } else {
        set s = ..Open(id, .sc)
        quit:$$$ISERR(sc) {}
    }
    if body.%IsDefined("stage") {
        set st = body.%Get("stage")
        if (st '= "") && '$LISTFIND($LISTFROMSTRING(..#Stages), st) { set sc = $$$ERROR($$$GeneralError, "Stage must be one of: " _ ..#Stages) quit {} }
        set s.Stage = $SELECT(st = "": "Concept", 1: st)
    }
    if body.%IsDefined("responseStyle") {
        set rs = body.%Get("responseStyle")
        if (rs '= "") && '$LISTFIND($LISTFROMSTRING(..#Styles), rs) { set sc = $$$ERROR($$$GeneralError, "Response style must be one of: " _ ..#Styles) quit {} }
        set s.ResponseStyle = rs
    }
    if body.%IsDefined("description") set s.Description = body.%Get("description")
    if body.%IsDefined("endpoint") set s.Endpoint = body.%Get("endpoint")
    if body.%IsDefined("protocol") set s.Protocol = body.%Get("protocol")
    if body.%IsDefined("topics") {
        // topics: an array of strings (or one comma separated string)
        do s.Topics.Clear()
        set tl = body.%Get("topics")
        if $ISOBJECT(tl) { set ti = tl.%GetIterator() while ti.%GetNext(, .u) { if $ZSTRIP(u, "<>W") '= "" do s.Topics.Insert($ZSTRIP(u, "<>W")) } }
        else { for j = 1:1:$LENGTH(tl, ",") { if $ZSTRIP($PIECE(tl, ",", j), "<>W") '= "" do s.Topics.Insert($ZSTRIP($PIECE(tl, ",", j), "<>W")) } }
    }
    if body.%IsDefined("attributes") {
        do s.Attributes.Clear()
        set it = body.attributes.%GetIterator()
        while it.%GetNext(, .a) {
            continue:($ZSTRIP(a.%Get("name"), "<>W") = "")
            set attr = ##class(Ens.ServiceRegistry.External.Attribute).%New()
            set attr.Name = $ZSTRIP(a.%Get("name"), "<>W"), attr.Value = a.%Get("value"), attr.Service = s
            do s.Attributes.Insert(attr)
        }
    }
    set s.LastModified = $ZDATETIME($ZTIMESTAMP, 3, 1, 3)
    set sc = s.%Save()
    quit:$$$ISERR(sc) {}
    quit ..Detail(s)
}

ClassMethod Delete(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    do ..Open(id, .sc)
    quit:$$$ISERR(sc) {}
    do ##class(Ens.ServiceRegistry.External.API).DeleteService(id)
    if ##class(Ens.ServiceRegistry.External.Service).%ExistsId(id) { set sc = $$$ERROR($$$GeneralError, "The service could not be deleted") quit {} }
    quit {"deleted": (id)}
}

}

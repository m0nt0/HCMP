/// Interoperability -> Queues, Jobs, Business Rules and Data Transformations (read-only lists; EnsPortal.Queues, EnsPortal.Jobs,
/// EnsPortal.Rules, EnsPortal.DataTransformations). The rule/DTL editors are %ZHCMP.Portal.Interop.Rules / Dtl.
Class %ZHCMP.Portal.Interop.Monitor Extends %RegisteredObject
{

/// Ens.Queue:Enumerate: name, message count, created.
ClassMethod Queues(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Ens.Queue", "Enumerate")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute()
    while rs.%Next() {
        do result.%Push({"name": (rs.%Get("Name")), "count": (+rs.%Get("Count")), "created": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("Created")))})
    }
    quit result
}

/// Ens.Job:Enumerate: one row per running interoperability job.
ClassMethod Jobs(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("Ens.Job", "Enumerate")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute()
    while rs.%Next() {
        do result.%Push({
            "job": (rs.%Get("Job")), "configName": (rs.%Get("ConfigName")), "mode": (rs.%Get("Mode")),
            "status": (rs.%Get("Status")), "detail": (rs.%Get("Detail")), "activeMessage": (rs.%Get("ActiveMessage")),
            "state": (rs.%Get("State"))
        })
    }
    quit result
}

/// Business rules = subclasses of Ens.Rule.Definition (the class-based rule editor format). system=1 also lists the ones that
/// ship with the product (Ens*, HS*, ...).
ClassMethod Rules(ns As %String, system As %Boolean = 0, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) []
    quit ..Subclasses("Ens.Rule.Definition", system)
}

/// Data transformations = subclasses of Ens.DataTransformDTL.
ClassMethod DTLs(ns As %String, system As %Boolean = 0, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) []
    quit ..Subclasses("Ens.DataTransformDTL", system)
}

ClassMethod Subclasses(super As %String, system As %Boolean) As %DynamicArray
{
    set result = []
    set statement = ##class(%SQL.Statement).%New()
    set sc = statement.%PrepareClassQuery("%Dictionary.ClassDefinition", "SubclassOf")
    quit:$$$ISERR(sc) result
    set rs = statement.%Execute(super)
    while rs.%Next() {
        set name = rs.%Get("Name")
        continue:('system && ..IsProduct(name))
        set ts = ##class(%Library.RoutineMgr).TS(name _ ".cls")
        set d = ##class(%Dictionary.CompiledClass).%OpenId(name)
        do result.%Push({
            "name": (name), "lastModified": (##class(%ZHCMP.Portal.Interop.Util).Iso($EXTRACT(ts, 1, 23))),
            "description": ($SELECT($ISOBJECT(d): $EXTRACT($TRANSLATE(d.Description, $CHAR(13, 10), "  "), 1, 200), 1: "")),
            "abstract": ($SELECT($ISOBJECT(d): ''d.Abstract, 1: 0))
        })
    }
    quit result
}

/// Classes that belong to the product, not to the user (hidden unless system=1).
ClassMethod IsProduct(name As %String) As %Boolean
{
    quit:($EXTRACT(name) = "%") 1
    set list = $LISTBUILD("Ens.", "EnsLib.", "EnsPortal.", "HS.", "HSMOD.", "HSLIB.", "EnsSearchTableClass.")
    set found = 0
    for i = 1:1:$LISTLENGTH(list) {
        if $EXTRACT(name, 1, $LENGTH($LIST(list, i))) = $LIST(list, i) set found = 1 quit
    }
    quit found
}

}

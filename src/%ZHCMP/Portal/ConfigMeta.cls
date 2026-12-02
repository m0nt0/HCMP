/// Field metadata for the typed config forms, read from the IRIS classes themselves
/// (%Dictionary.CompiledProperty: type, MINVAL/MAXVAL/VALUELIST/DISPLAYLIST, Description). Present on every
/// instance, no network. `area` is whitelisted (the Config* areas plus SecuritySettings = Security.System).
Class %ZHCMP.Portal.ConfigMeta Extends %RegisteredObject
{

ClassMethod ClassFor(area As %String) As %String
{
    if area = "SecuritySettings" quit "Security.System"
    if (","_##class(%ZHCMP.Portal.ConfigSingleton).AllowedAreas()_","_##class(%ZHCMP.Portal.ConfigList).AllowedAreas()_",") [ (","_area_",") quit "Config."_area
    quit ""
}

/// {"area":..,"props":{Name:{type:boolean|integer|enum|string,min,max,values:[..],labels:[..],help,restart}}}
ClassMethod Get(area As %String, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK, cls = ..ClassFor(area)
    if cls = "" {
        set sc = $$$ERROR($$$GeneralError, "Unknown configuration area")
        quit {}
    }
    set props = {}
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM %Dictionary.CompiledProperty WHERE parent = ? AND Private = 0", cls)
    while rs.%Next() {
        continue:($EXTRACT(rs.%Get("Name")) = "%")
        set p = ##class(%Dictionary.CompiledProperty).%OpenId(cls_"||"_rs.%Get("Name"))
        continue:'$ISOBJECT(p)
        set m = {}
        set type = $CASE(p.RuntimeType, "%Library.Boolean": "boolean", "%Library.Integer": "integer", : "string")
        set vl = p.Parameters.GetAt("VALUELIST")
        if vl '= "" {
            set type = "enum", m.values = [], m.labels = []
            set dl = p.Parameters.GetAt("DISPLAYLIST"), sep = $EXTRACT(vl)
            for i = 2:1:$LENGTH(vl, sep) {
                do m.values.%Push($PIECE(vl, sep, i))
                do m.labels.%Push($SELECT(dl '= "": $PIECE(dl, $EXTRACT(dl), i), 1: $PIECE(vl, sep, i)))
            }
        }
        set m.type = type
        if type = "integer" {
            if p.Parameters.GetAt("MINVAL") '= "" set m.min = +p.Parameters.GetAt("MINVAL")
            if p.Parameters.GetAt("MAXVAL") '= "" set m.max = +p.Parameters.GetAt("MAXVAL")
        }
        // Description is HTML: strip tags, collapse whitespace, keep the first sentence as help
        set d = $REPLACE($REPLACE($REPLACE(p.Description, $C(13), " "), $C(10), " "), "&nbsp;", " ")
        set plain = "", inTag = 0
        for i = 1:1:$LENGTH(d) {
            set c = $EXTRACT(d, i)
            if c = "<" { set inTag = 1, plain = plain_" " } elseif c = ">" { set inTag = 0 } elseif 'inTag { set plain = plain_c }
        }
        while plain [ "  " { set plain = $REPLACE(plain, "  ", " ") }
        set plain = $ZSTRIP(plain, "<>W")
        set first = $PIECE(plain, ". ", 1)
        if ($LENGTH(plain, ". ") > 1) && ($EXTRACT(first, *) '= ".") set first = first_"."
        set m.help = first
        do m.%Set("restart", ($ZCONVERT(plain, "L") [ "restart"), "boolean")
        do props.%Set(rs.%Get("Name"), m)
    }
    quit {"area": (area), "class": (cls), "props": (props)}
}

}

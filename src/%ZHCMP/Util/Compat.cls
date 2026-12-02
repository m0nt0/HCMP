/// Reads of columns/properties that only some IRIS versions have (HCMP runs on 2024.1 to 2026.3).
Class %ZHCMP.Util.Compat [ Abstract ]
{

/// A result set column, or `default` when this version's query has no such column.
ClassMethod Col(rs As %SQL.StatementResult, name As %String, default As %String = "") As %String
{
    try { set v = rs.%Get(name) } catch { set v = default }
    quit v
}

/// An object property, or `default` when this version's class has no such property.
ClassMethod Prop(obj As %RegisteredObject, name As %String, default As %String = "") As %String
{
    try { set v = $PROPERTY(obj, name) } catch { set v = default }
    quit v
}

/// Sets an object property only when this version's class has it (a setting the version lacks is dropped).
ClassMethod Set(obj As %RegisteredObject, name As %String, value As %String)
{
    try { set $PROPERTY(obj, name) = value } catch { }
}

/// Self-check: do ##class(%ZHCMP.Util.Compat).Test()
ClassMethod Test()
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT 1 AS A")
    do rs.%Next()
    write $SELECT((..Col(rs, "A") = 1) && (..Col(rs, "NoSuchColumn", "d") = "d") && (..Prop(rs, "NoSuchProp", "d") = "d"): "Compat OK", 1: "Compat FAILED"), !
}

}

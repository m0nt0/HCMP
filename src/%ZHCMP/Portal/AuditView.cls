/// The HCMP audit log (%ZHCMP.Data.AuditLog, every settings/sync/install/interop change HCMP made) as a filterable, paged list.
/// GET /audit-log needs HCMP_Security (%ZHCMP.REST.Authz). Messages never carry secrets or request bodies (see Dispatch:InteropAudit).
Class %ZHCMP.Portal.AuditView Extends %RegisteredObject
{

/// f: category, user (actor, contains), target (contains), text (contains), from, to (UTC ISO), page, pageSize.
ClassMethod Search(f As %DynamicObject) As %DynamicObject
{
    set where = "1 = 1", n = 0
    if f.%Get("category") '= "" set where = where _ " AND Category = ?", n = n + 1, p(n) = f.%Get("category")
    if f.%Get("user") '= "" set where = where _ " AND Actor [ ?", n = n + 1, p(n) = f.%Get("user")
    if f.%Get("target") '= "" set where = where _ " AND TargetNode [ ?", n = n + 1, p(n) = f.%Get("target")
    if f.%Get("text") '= "" set where = where _ " AND Message [ ?", n = n + 1, p(n) = f.%Get("text")
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("from"))
    if v '= "" set where = where _ " AND WhenUTC >= ?", n = n + 1, p(n) = v
    set v = ##class(%ZHCMP.Portal.Interop.Util).Ts(f.%Get("to"))
    if v '= "" set where = where _ " AND WhenUTC <= ?", n = n + 1, p(n) = v
    set p = n
    set size = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("pageSize"), 50, 1, 200)
    set page = ##class(%ZHCMP.Portal.Interop.Util).Num(f.%Get("page"), 1, 1, 1000000)
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) FROM %ZHCMP_Data.AuditLog WHERE " _ where, p...)
    do rs.%Next()
    set total = +rs.%GetData(1), rows = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID, WhenUTC, Actor, Category, Message, TargetNode FROM %ZHCMP_Data.AuditLog WHERE " _ where _ " ORDER BY ID DESC LIMIT " _ size _ " OFFSET " _ ((page - 1) * size), p...)
    while rs.%Next() {
        do rows.%Push({"id": (rs.%Get("ID")), "when": (##class(%ZHCMP.Portal.Interop.Util).Iso(rs.%Get("WhenUTC"))), "actor": (rs.%Get("Actor")), "category": (rs.%Get("Category")), "message": (rs.%Get("Message")), "target": (rs.%Get("TargetNode"))})
    }
    set cats = []
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT DISTINCT Category FROM %ZHCMP_Data.AuditLog ORDER BY Category")
    while rs.%Next() { do cats.%Push(rs.%Get("Category")) }
    quit {"total": (total), "page": (page), "pageSize": (size), "rows": (rows), "categories": (cats)}
}

}

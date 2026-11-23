/// Interoperability -> DICOM (EnsLib.DICOM.*), M18 phase 5: the association contexts (AE titles + presentation contexts,
/// EnsLib.DICOM.Util.AssociationContext) with create/edit/delete, and the dataset of a DICOM message body as an element tree
/// (read-only, used by the Message Viewer). The DICOM dictionary page and the live association monitor are not covered.
/// Errors containing "not found" -> 404 (Dispatch).
Class %ZHCMP.Portal.Interop.Dicom Extends %RegisteredObject
{

ClassMethod Row(a) As %DynamicObject [ Private ]
{
    set pcs = []
    for i = 1:1:a.PresentationContexts.Count() {
        set pc = a.PresentationContexts.GetAt(i)
        set ts = []
        for j = 1:1:pc.TransferSyntaxes.Count() do ts.%Push(pc.TransferSyntaxes.GetAt(j))
        do pcs.%Push({"abstractSyntax": (pc.AbstractSyntax), "transferSyntaxes": (ts)})
    }
    quit {"id": (a.%Id()), "name": (a.Name), "callingAET": (a.CallingAET), "calledAET": (a.CalledAET), "description": (a.Description), "contexts": (pcs)}
}

ClassMethod List(ns As %String, Output sc As %Status) As %DynamicArray
{
    new $NAMESPACE
    set result = []
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) result
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT ID FROM EnsLib_DICOM_Util.AssociationContext ORDER BY CallingAET, CalledAET")
    while rs.%Next() {
        set a = ##class(EnsLib.DICOM.Util.AssociationContext).%OpenId(rs.%Get("ID"))
        do:$ISOBJECT(a) result.%Push(..Row(a))
    }
    quit result
}

/// id "" = create. body: name, callingAET, calledAET, description, contexts [{abstractSyntax, transferSyntaxes}].
ClassMethod Save(ns As %String, id As %String, body As %DynamicObject, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if id = "" {
        set a = ##class(EnsLib.DICOM.Util.AssociationContext).%New()
    } else {
        set a = ##class(EnsLib.DICOM.Util.AssociationContext).%OpenId(id)
        if '$ISOBJECT(a) { set sc = $$$ERROR($$$GeneralError, "Association context not found: " _ id) quit {} }
    }
    // the AE titles are the key of the record: set on create only
    if id = "" set a.CallingAET = $ZSTRIP(body.%Get("callingAET"), "<>W"), a.CalledAET = $ZSTRIP(body.%Get("calledAET"), "<>W")
    if body.%IsDefined("name") set a.Name = body.%Get("name")
    if body.%IsDefined("description") set a.Description = body.%Get("description")
    if (a.CallingAET = "") || (a.CalledAET = "") { set sc = $$$ERROR($$$GeneralError, "The calling and called AE titles are required") quit {} }
    if (($LENGTH(a.CallingAET) > 16) || ($LENGTH(a.CalledAET) > 16)) { set sc = $$$ERROR($$$GeneralError, "An AE title has at most 16 characters") quit {} }
    if (id = "") && ##class(EnsLib.DICOM.Util.AssociationContext).%ExistsId(a.CallingAET _ "||" _ a.CalledAET) { set sc = $$$ERROR($$$GeneralError, "An association context for " _ a.CallingAET _ " -> " _ a.CalledAET _ " already exists") quit {} }
    if body.%IsDefined("contexts") {
        do a.PresentationContexts.Clear()
        set it = body.contexts.%GetIterator()
        while it.%GetNext(, .c) {
            continue:($ZSTRIP(c.%Get("abstractSyntax"), "<>W") = "")
            set pc = ##class(EnsLib.DICOM.Util.PresentationContext).%New()
            set pc.AbstractSyntax = $ZSTRIP(c.%Get("abstractSyntax"), "<>W")
            // transferSyntaxes: an array of UIDs (or one comma separated string)
            set tl = c.%Get("transferSyntaxes")
            if '$ISOBJECT(tl) set tl = $LISTTOSTRING($LISTFROMSTRING(tl, ","))
            if $ISOBJECT(tl) { set ti = tl.%GetIterator() while ti.%GetNext(, .u) { if $ZSTRIP(u, "<>W") '= "" do pc.TransferSyntaxes.Insert($ZSTRIP(u, "<>W")) } }
            else { for j = 1:1:$LENGTH(tl, ",") { if $ZSTRIP($PIECE(tl, ",", j), "<>W") '= "" do pc.TransferSyntaxes.Insert($ZSTRIP($PIECE(tl, ",", j), "<>W")) } }
            do a.PresentationContexts.Insert(pc)
        }
    }
    set sc = a.%Save()
    quit:$$$ISERR(sc) {}
    quit ..Row(a)
}

ClassMethod Delete(ns As %String, id As %String, Output sc As %Status) As %DynamicObject
{
    new $NAMESPACE
    quit:'##class(%ZHCMP.Portal.Interop.Util).Enter(ns, .sc) {}
    if '##class(EnsLib.DICOM.Util.AssociationContext).%ExistsId(id) { set sc = $$$ERROR($$$GeneralError, "Association context not found: " _ id) quit {} }
    set sc = ##class(EnsLib.DICOM.Util.AssociationContext).%DeleteId(id)
    quit {"deleted": (id)}
}

/// A DICOM document body as {sourceAET, destinationAET, commandSet:[elements], dataSet:[elements]}; an element is {tag, vr, name, value, items}.
/// The product writes the XML view to a device: it goes to a temp file, never to the response.
ClassMethod Render(doc) As %DynamicObject
{
    set out = {"sourceAET": (doc.SourceAET), "destinationAET": (doc.DestinationAET), "commandSet": [], "dataSet": []}
    try {
        set out.commandSet = ..Elements(doc.CommandSet)
        set out.dataSet = ..Elements(doc.DataSet)
    } catch e {
        set out.error = $SYSTEM.Status.GetErrorText(e.AsStatus())
    }
    quit out
}

ClassMethod Elements(ds) As %DynamicArray [ Private ]
{
    quit:'$ISOBJECT(ds) []
    set file = ##class(%File).TempFilename("xml"), old = $IO
    open file:"NWS":2
    use file
    try { do ds.OutputXmlToDevice() } catch e { use old close file do ##class(%File).Delete(file) throw e }
    use old
    close file
    set s = ##class(%Stream.FileCharacter).%New()
    set sc = s.LinkToFile(file)
    set root = ##class(%ZHCMP.Portal.Interop.Xml).ToJson(s, .sc)
    kill s
    do ##class(%File).Delete(file)
    quit:$$$ISERR(sc) []
    quit ..Convert(root)
}

/// <element tag vr name>value</element> / <item> nodes -> [{tag, vr, name, value, items}].
ClassMethod Convert(node As %DynamicObject) As %DynamicArray [ Private ]
{
    set out = [], it = node.c.%GetIterator()
    while it.%GetNext(, .k) {
        set e = {"tag": (k.a.%Get("tag")), "vr": (k.a.%Get("vr")), "name": (k.a.%Get("name")), "value": ($EXTRACT($ZSTRIP($ZSTRIP(k.%Get("x"), "<>C"), "<>W"), 1, 1000))}
        if k.t = "item" { do e.%Set("name", "item") }
        if k.c.%Size() { do e.%Set("items", ..Convert(k)) }
        do out.%Push(e)
        quit:(out.%Size() >= 1000)
    }
    quit out
}

}

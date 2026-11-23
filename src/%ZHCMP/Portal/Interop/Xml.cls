/// XML <-> JSON tree for the BPL and Record Map XData (M18 phase 4). Generic on purpose: the BPL / record map documents are edited
/// as {t: element name, a: {attributes}, x: text, c: [children]} so every activity (also ones the editor has no form for, and code
/// blocks) survives a save unchanged; the product's own parser (Ens.BPL.Parser, EnsLib.RecordMap.Model.Record) validates the result.
Class %ZHCMP.Portal.Interop.Xml Extends %RegisteredObject
{

/// XML stream/string -> root node. sc is an error when the XML is not well formed.
ClassMethod ToJson(xml, Output sc As %Status) As %DynamicObject
{
    set sc = $$$OK
    if '$ISOBJECT(xml) {
        set s = ##class(%Stream.TmpCharacter).%New()
        do s.Write(xml)
        set xml = s
    }
    do xml.Rewind()
    // KeepWhiteSpace=1: code blocks keep their indentation (a code line must not start in column 1, that is a label)
    set sc = ##class(%XML.TextReader).ParseStream(xml, .reader, , , , , 1)
    quit:$$$ISERR(sc) {}
    set depth = 0, root = ""
    while reader.Read() {
        if reader.NodeType = "element" {
            set n = {"t": (reader.Name), "a": {}, "c": []}
            for i = 1:1:reader.AttributeCount {
                do reader.MoveToAttributeIndex(i)
                do n.a.%Set(reader.Name, reader.Value)
            }
            if depth { do stack(depth).c.%Push(n) } else { set root = n }
            set depth = depth + 1, stack(depth) = n // empty elements get an endelement too
        } elseif reader.NodeType = "endelement" {
            if depth { kill stack(depth) set depth = depth - 1 }
        } elseif ((reader.NodeType = "chars") || (reader.NodeType = "cdata")) && depth {
            set v = reader.Value
            if '$MATCH(v, "\s*") do stack(depth).%Set("x", stack(depth).%Get("x") _ v)
        }
    }
    quit:'$ISOBJECT(root) {}
    quit root
}

/// Node tree -> indented XML text (root gets the extra attribute xmlns when ns is given). Throws on malformed nodes.
ClassMethod FromJson(node As %DynamicObject, ns As %String = "") As %String
{
    set out = ""
    do ..Emit(node, 0, ns, .out)
    quit out
}

ClassMethod Name(s) As %Boolean [ Private ]
{
    quit $MATCH(s, "[A-Za-z_][A-Za-z0-9_.-]*") && ($LENGTH(s) <= 64)
}

ClassMethod Esc(s As %String) As %String [ Private ]
{
    quit $REPLACE($REPLACE($REPLACE($REPLACE($REPLACE($REPLACE(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), """", "&quot;"), $CHAR(10), "&#10;"), $CHAR(13), "&#13;")
}

ClassMethod Emit(n As %DynamicObject, depth As %Integer, ns As %String, ByRef out As %String) [ Private ]
{
    if (depth > 60) || '$ISOBJECT(n) || '..Name(n.%Get("t")) throw ##class(%Exception.StatusException).CreateFromStatus($$$ERROR($$$GeneralError, "Invalid document element"))
    set pad = $JUSTIFY("", depth * 2), tag = n.%Get("t")
    set line = pad _ "<" _ tag
    if ns '= "" set line = line _ " xmlns=""" _ ..Esc(ns) _ """"
    if $ISOBJECT(n.%Get("a")) {
        set it = n.a.%GetIterator()
        while it.%GetNext(.k, .v) {
            if '..Name(k) throw ##class(%Exception.StatusException).CreateFromStatus($$$ERROR($$$GeneralError, "Invalid attribute name: " _ k))
            set line = line _ " " _ k _ "=""" _ ..Esc($SELECT($ISOBJECT(v): "", 1: v)) _ """"
        }
    }
    set text = n.%Get("x"), kids = n.%Get("c")
    if '$ISOBJECT(kids) set kids = []
    if (text = "") && (kids.%Size() = 0) {
        set out = out _ line _ "/>" _ $CHAR(10)
        quit
    }
    set out = out _ line _ ">"
    if text '= "" {
        set out = out _ $SELECT(text [ "]]>": ..Esc(text), 1: "<![CDATA[" _ text _ "]]>")
    }
    if kids.%Size() {
        set out = out _ $CHAR(10)
        for i = 0:1:kids.%Size() - 1 { do ..Emit(kids.%Get(i), depth + 1, "", .out) }
        set out = out _ pad
    }
    set out = out _ "</" _ tag _ ">" _ $CHAR(10)
}

}

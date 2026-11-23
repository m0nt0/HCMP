/// Test helper: makes a Suspended message (no stock fixture item suspends a message by itself). Used by tests/api/interop2_test.py.
Class HCMPDemo.Util Extends %RegisteredObject
{

/// A request Router -> FileOut in a new session, status Suspended. Returns the header id.
ClassMethod MakeSuspended(text As %String = "suspended demo") As %String
{
    set req = ##class(HCMPDemo.Msg.Request).%New()
    set req.Text = text, req.Seq = 1
    set sc = req.%Save()
    set sc = ##class(Ens.MessageHeader).NewRequestMessage(.hdr, req, .session)
    set hdr.SourceConfigName = "Router", hdr.TargetConfigName = "FileOut"
    set sc = hdr.%Save()
    do hdr.SetStatus(5)
    quit hdr.%Id()
}

/// M18 phase 5 (tests/api/interop5_test.py): an HL7 v2 ADT_A01 message (doc type 2.5:ADT_A01, with an extra ZZZ segment) sent Router -> FileOut.
/// Returns the header id.
ClassMethod MakeHL7() As %String
{
    set cr = $CHAR(13)
    set text = "MSH|^~\&|HCMPDEMO|LAB|EHR|HOSP|20261123101500||ADT^A01|MSG0001|P|2.5" _ cr _ "EVN|A01|20261123101500" _ cr
        _ "PID|1||12345^^^HOSP^MR||DOE^JOHN^Q||19800101|M|||1 MAIN ST^^BOSTON^MA^02101" _ cr _ "PV1|1|I|ICU^101^A" _ cr _ "ZZZ|custom note"
    set msg = ##class(EnsLib.HL7.Message).ImportFromString(text, .sc)
    set msg.DocType = "2.5:ADT_A01"
    set sc = msg.%Save()
    set sc = ##class(Ens.MessageHeader).NewRequestMessage(.hdr, msg, .session)
    set hdr.SourceConfigName = "Router", hdr.TargetConfigName = "FileOut"
    set sc = hdr.%Save()
    quit hdr.%Id()
}

/// A DICOM document with a patient name and id in its dataset, as a message. Returns the header id.
ClassMethod MakeDicom() As %String
{
    set d = ##class(EnsLib.DICOM.Document).%New()
    set sc = d.SetValueAt("DOE^JOHN", "DataSet.(0010,0010)", "set")
    set sc = d.SetValueAt("12345", "DataSet.(0010,0020)", "set")
    set sc = d.%Save()
    set sc = ##class(Ens.MessageHeader).NewRequestMessage(.hdr, d, .session)
    set hdr.SourceConfigName = "Router", hdr.TargetConfigName = "FileOut"
    set sc = hdr.%Save()
    quit hdr.%Id()
}

/// Same with a body that cannot be edited as text (HCMPDemo.Msg.Plain).
ClassMethod MakeSuspendedPlain() As %String
{
    set req = ##class(HCMPDemo.Msg.Plain).%New()
    set req.Text = "plain"
    set sc = req.%Save()
    set sc = ##class(Ens.MessageHeader).NewRequestMessage(.hdr, req, .session)
    set hdr.SourceConfigName = "Router", hdr.TargetConfigName = "FileOut"
    set sc = hdr.%Save()
    do hdr.SetStatus(5)
    quit hdr.%Id()
}

}

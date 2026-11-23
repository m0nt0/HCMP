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

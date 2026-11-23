/// Builds the installer class HCMPBoot.Install carrying a fresh export of every %ZHCMP class as payload: the text of the class
/// (without the payload) was kept in ^%ZHCMP.Boot when HCMP was installed (HCMPBoot.Install:StoreTemplate). Used by
/// scripts/build-installer.sh (dist/HCMP.xml) and by %ZHCMP.Install.Remote (Atelier upload of this one class to another node).
Class %ZHCMP.Install.Boot Extends %RegisteredObject
{

/// Writes the full class source (UDL) to file.
ClassMethod Write(file As %String) As %Status
{
    quit:'$data(^%ZHCMP.Boot) $$$ERROR($$$GeneralError, "Installer template missing (^%ZHCMP.Boot): HCMPBoot.Install has not been loaded on this instance")
    set xml = ##class(%File).TempFilename("xml")
    set sc = $SYSTEM.OBJ.ExportPackage("%ZHCMP", xml, "/nodisplay")
    if $$$ISOK(sc) {
        set out = ##class(%Stream.FileCharacter).%New()
        set sc = out.LinkToFile(file)
    }
    if $$$ISOK(sc) {
        set i = ""
        for {
            set i = $order(^%ZHCMP.Boot(i), 1, line)
            quit:(i = "")
            do out.WriteLine(line)
        }
        do out.WriteLine("XData Payload [ MimeType = text/plain ]"), out.WriteLine("{")
        set in = ##class(%Stream.FileBinary).%New()
        set sc = in.LinkToFile(xml)
        while $$$ISOK(sc) && 'in.AtEnd { do out.WriteLine($SYSTEM.Encryption.Base64Encode(in.Read(57), 1)) }
        do out.WriteLine("}"), out.WriteLine(""), out.WriteLine("}")
        set:$$$ISOK(sc) sc = out.%Save()
    }
    do ##class(%File).Delete(xml)
    quit sc
}

}

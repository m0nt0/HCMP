/// Encryption at rest for node credentials (doc/plan.md §5/§10). AES-256-CBC via $SYSTEM.Encryption with a
/// random per-value IV; the 256-bit key lives in <mgr>/imphc-node.key (created on first use, chmod 600),
/// not in the IMPHC database, so a copy of the database/backup alone does not reveal the passwords.
/// Chosen over IRIS managed-key/data-element encryption because that needs an activated key
/// (Encryption page) and would make IMPHC unusable on instances that have none; the key file is
/// node-local on purpose (never replicated).
Class IMPHC.Util.Secrets Extends %RegisteredObject
{

ClassMethod KeyFile() As %String
{
    quit ##class(%File).ManagerDirectory() _ "imphc-node.key"
}

/// Creates the key file if missing, never overwrites it. Returns 1 when it was created.
ClassMethod EnsureKey() As %Boolean
{
    quit:##class(%File).Exists(..KeyFile()) 0
    do ..Key()
    quit 1
}

ClassMethod Key() As %String [ Private ]
{
    set file = ..KeyFile()
    set stream = ##class(%Stream.FileCharacter).%New()
    if ##class(%File).Exists(file) {
        do stream.LinkToFile(file)
        quit $SYSTEM.Encryption.Base64Decode(stream.Read(100))
    }
    set key = $SYSTEM.Encryption.GenCryptRand(32)
    do stream.LinkToFile(file)
    do stream.Write($SYSTEM.Encryption.Base64Encode(key))
    do stream.%Save()
    do $ZF(-100, "", "chmod", "600", file)
    quit key
}

ClassMethod Encrypt(plain As %String) As %String
{
    quit:(plain = "") ""
    set iv = $SYSTEM.Encryption.GenCryptRand(16)
    quit $SYSTEM.Encryption.Base64Encode(iv _ $SYSTEM.Encryption.AESCBCEncrypt($ZCVT(plain, "O", "UTF8"), ..Key(), iv))
}

ClassMethod Decrypt(stored As %String) As %String
{
    quit:(stored = "") ""
    set raw = $SYSTEM.Encryption.Base64Decode(stored)
    quit $ZCVT($SYSTEM.Encryption.AESCBCDecrypt($EXTRACT(raw, 17, *), ..Key(), $EXTRACT(raw, 1, 16)), "I", "UTF8")
}

}

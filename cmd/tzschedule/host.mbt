///|
#external
priv type FileRead

///|
// The Node adapter only reads bounded byte buffers, hashes, and sets exit
// status. It does not parse calendars or consult the system time zone.
extern "js" fn read_file(
  location : String,
  child : String,
  limit : Int32,
) -> FileRead =
  #| (location, child, limit) => {
  #|   const fs = process.getBuiltinModule("node:fs");
  #|   const path = process.getBuiltinModule("node:path");
  #|   try {
  #|     let target = location;
  #|     if (child !== "") {
  #|       const root = fs.realpathSync.native(location);
  #|       target = fs.realpathSync.native(path.join(root, child));
  #|       const relative = path.relative(root, target);
  #|       if (!relative || path.isAbsolute(relative) || relative === ".." || relative.startsWith(".." + path.sep)) {
  #|         return {error: "snapshot file resolves outside the snapshot directory"};
  #|       }
  #|     }
  #|     const prior = fs.statSync(target);
  #|     if (!prior.isFile()) return {error: "expected a regular file"};
  #|     const fd = fs.openSync(target, "r");
  #|     try {
  #|       const info = fs.fstatSync(fd);
  #|       if (!info.isFile()) return {error: "expected a regular file"};
  #|       if (info.size > limit) return {error: "file exceeds " + limit + " bytes"};
  #|       const bytes = new Uint8Array(info.size);
  #|       let offset = 0;
  #|       while (offset < bytes.length) {
  #|         const n = fs.readSync(fd, bytes, offset, bytes.length - offset, offset);
  #|         if (n === 0) return {error: "file changed during read"};
  #|         offset += n;
  #|       }
  #|       const after = fs.fstatSync(fd);
  #|       if (after.size !== info.size || after.mtimeMs !== info.mtimeMs || after.ctimeMs !== info.ctimeMs) {
  #|         return {error: "file changed during read"};
  #|       }
  #|       return {error: "", bytes};
  #|     } finally {
  #|       fs.closeSync(fd);
  #|     }
  #|   } catch (err) {
  #|     return {error: "cannot read file (" + String(err.code || err.name) + ")"};
  #|   }
  #| }

///|
extern "js" fn FileRead::error(self : FileRead) -> String =
  #| read => read.error

///|
extern "js" fn FileRead::bytes(self : FileRead) -> Bytes =
  #| read => read.bytes

///|
extern "js" fn sha256(bytes : Bytes) -> String =
  #| bytes => process.getBuiltinModule("node:crypto").createHash("sha256").update(bytes).digest("hex")

///|
extern "js" fn set_exit_status(code : Int32) -> Unit =
  #| code => { process.exitCode = code; }

///|
extern "js" fn write_stderr(message : String) -> Unit =
  #| message => { console.error(message); }

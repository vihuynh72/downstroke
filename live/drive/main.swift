import AppKit

setbuf(stdout, nil)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let wanted = CommandLine.arguments.dropFirst()
// Whatever hangs, the rest gets its turn.
Thread {
    Thread.sleep(forTimeInterval: Double(ProcessInfo.processInfo.environment["LIMIT"] ?? "420")!)
    note("WRONG  \(current) took too long"); picture("it took too long")
    shell("pkill -9 -x \(theApp.deletingPathExtension().lastPathComponent)"); exit(1)
}.start()
/// What the bar shows all the time.
let watch = BarWatch()
for name in wanted {
    guard let test = cases[name] else { note("there is no case \(name)"); continue }
    current = name
    title(name)
    test()
    sheet(name)
    note("the app \(isAlive ? "lives, \(memory()) MB" : "is not running")")
}
title("the end")
for failure in failures { note("WRONG  \(failure)") }
note("\(failures.count) wrong")
if isAlive { kill(pid, SIGKILL) }
shell("pkill -x TextEdit; pkill -x Terminal; pkill -x Safari; pkill -x 'Google Chrome'; pkill -f live/serve.py")
exit(0)

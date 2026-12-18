// Install a local build on the development Mac. Never use "open -n" or force quit.
import AppKit
import Darwin

func fail(_ message:String) -> Never {
    FileHandle.standardError.write(Data((message+"\n").utf8))
    exit(1)
}
func run(_ executable:String, _ arguments:[String]) throws -> Int32 {
    let task=Process()
    task.executableURL=URL(fileURLWithPath:executable)
    task.arguments=arguments
    try task.run()
    task.waitUntilExit()
    return task.terminationStatus
}
let fm=FileManager.default
let env=ProcessInfo.processInfo.environment
let root=env["SODARA_BUILD"] ?? NSHomeDirectory()+"/Library/Caches/SodaraBuild"
let source=URL(fileURLWithPath:root).appendingPathComponent("dist/Sodara.app")
let destination=URL(fileURLWithPath:"/Applications/Sodara.app")
let identifier="app.sodara.studio"
func running() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier:identifier).filter{!$0.isTerminated}
}
func version(_ url:URL) -> String? {
    guard let bundle=Bundle(url:url),bundle.bundleIdentifier==identifier else {return nil}
    return bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String
}
func verify(_ url:URL) throws {
    guard try run("/usr/bin/codesign",["--verify","--deep","--strict",url.path])==0 else {
        fail("应用签名验证失败，已停止安装。")
    }
}
guard let next=version(source) else {fail("请先构建 Sodara。")}
try verify(source)
let installed=fm.fileExists(atPath:destination.path)
if installed {
    guard let current=version(destination), (try destination.resourceValues(forKeys:[.isSymbolicLinkKey])).isSymbolicLink != true else {
        fail("目标位置不是可升级的 Sodara 应用。")
    }
    if next.compare(current,options:.numeric) == .orderedAscending {fail("已安装更新的版本，跳过降级。")}
    if try run("/usr/bin/diff",["-qr",source.path,destination.path])==0 {
        print("已安装同一构建，保持当前会话。")
        exit(0)
    }
}
let stage=destination.deletingLastPathComponent().appendingPathComponent(".Sodara-install-"+UUID().uuidString)
try fm.createDirectory(at:stage,withIntermediateDirectories:false)
defer {try? fm.removeItem(at:stage)}
let copy=stage.appendingPathComponent("Sodara.app")
try fm.copyItem(at:source,to:copy)
try verify(copy)
let active=running()
guard active.allSatisfy({$0.bundleURL?.standardizedFileURL.path==destination.path}) else {
    fail("检测到其他位置运行的 Sodara，请先保存并退出该副本。")
}
for app in active where !app.terminate() {fail("正常退出请求未完成，保留当前版本。")}
let deadline=Date().addingTimeInterval(60)
while !running().isEmpty && Date()<deadline {
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.2))
}
guard running().isEmpty else {fail("Sodara 尚未退出，更新已取消。")}
if installed {
    guard renamex_np(copy.path,destination.path,UInt32(RENAME_SWAP))==0 else {fail("安装未完成，原应用已保留。")}
} else {
    try fm.moveItem(at:copy,to:destination)
}
guard try run("/usr/bin/open",[destination.path])==0 else {fail("已安装，但未能启动应用。")}
print("已安装并打开 Sodara "+next)

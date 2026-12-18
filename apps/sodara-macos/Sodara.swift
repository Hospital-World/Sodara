import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate:NSObject,NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification:Notification) {
        signal(SIGPIPE,SIG_IGN)
        NSApp.setActivationPolicy(.regular)
        // Load the mark directly instead of inheriting a cached Launch Services icon.
        if let url=Bundle.main.url(forResource:"SodaraMark",withExtension:"png"),
           let mark=NSImage(contentsOf:url) {
            mark.isTemplate=false
            NSApp.applicationIconImage=mark
            NSApp.dockTile.display()
        }
        NSApp.activate(ignoringOtherApps:true)
        Workspace.shared.calibrationEnabled=true
        Workspace.shared.scheduleCalibration()
    }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        let store=Workspace.shared
        if store.jobs.contains(where:\.dirty) || store.taskCount>0 || store.operation != nil {
            if !store.confirm("仍有任务或未保存的校对。退出后本次会话将结束。","退出"){return .terminateCancel}
        }
        store.calibrationEnabled=false
        store.stopCalibration()
        store.cancelAll()
        store.transfer?.cancel()
        return .terminateNow
    }
}

@main
struct SodaraApp:App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store=Workspace.shared
    @StateObject private var appearance=AppearanceSettings()
    var body:some Scene {
        Window("Sodara",id:"studio") {
            Studio().environmentObject(store).environmentObject(appearance)
                .frame(minWidth:940,minHeight:625)
                .onOpenURL {url in if url.isFileURL {store.add([url])}}
        }
        .defaultSize(width:1180,height:780)
        .commands {
            CommandGroup(replacing:.newItem){
                Button("新建提取"){store.newExtraction()}.keyboardShortcut("n")
                Button("打开文档…"){store.choose()}.keyboardShortcut("o")
                Button("粘贴图片"){store.paste()}.keyboardShortcut("v",modifiers:[.command,.shift])
            }
            CommandGroup(replacing:.appSettings) {
                Button("偏好设置…"){store.section = .settings}.keyboardShortcut(",")
            }
            CommandGroup(after:.saveItem) {
                Button("导出当前文档…"){if let i=store.current {store.requestExport([store.jobs[i]])}}
                    .keyboardShortcut("e").disabled(store.current==nil || store.section != .extract)
            }
        }
        MenuBarExtra {
            Tray().environmentObject(store)
        } label: {
            Image(nsImage: MenuBarMark.image)
                .renderingMode(.template)
                .accessibilityLabel("Sodara")
        }
    }
}
struct Tray: View {
    @Environment(\.openWindow) var openWindow
    @EnvironmentObject var store:Workspace
    func show(){openWindow(id:"studio");NSApp.activate(ignoringOtherApps:true)}
    var body: some View {
        Button("打开工作台"){show();store.section = .extract}
        Button("从剪贴板提取"){show();store.paste()}
        Button("选择文档…"){show();store.choose()}
        Divider()
        Button("模型管理"){show();store.section = .models}
        Button("退出 Sodara"){NSApp.terminate(nil)}
    }
}


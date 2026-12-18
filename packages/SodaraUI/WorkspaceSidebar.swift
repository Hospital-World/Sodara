// Adapted for Sodara from KMnO4-zx/Toccata @ 40d06410, Apache-2.0.
// Reworked for document sessions, new extraction, and bottom navigation.
import SwiftUI

enum WorkspaceSection:String, CaseIterable, Identifiable {
    case extract="文档提取"
    case queue="任务队列"
    case models="模型管理"
    case settings="偏好设置"
    case about="关于 Sodara"
    var id:String {rawValue}
    var symbol:String {
        switch self {
        case .extract:return "square.and.pencil"
        case .queue:return "square.stack"
        case .models:return "square.and.arrow.down"
        case .settings:return "slider.horizontal.3"
        case .about:return "info.circle"
        }
    }
}

private struct SidebarItem:View {
    let label:String
    let icon:String
    var selected=false
    var accessory=""
    var count:Int=0
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            HStack(spacing:10) {
                Image(systemName:icon).font(.system(size:15,weight:.regular)).frame(width:19)
                Text(label).font(.system(size:14,weight:selected ? .medium:.regular)).lineLimit(1)
                Spacer(minLength:0)
                if count>0 {
                    Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(Palette.quiet)
                }
                if !accessory.isEmpty {
                    Image(systemName:accessory).font(.system(size:11,weight:.medium)).foregroundStyle(Palette.quiet)
                }
            }.padding(.horizontal,11).frame(height:37)
             .background(selected ? Palette.wash:hover ? Palette.hover:Color.clear,in:RoundedRectangle(cornerRadius:9))
             .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hover=$0}
         .accessibilityAddTraits(selected ? [.isSelected]:[])
    }
}

struct SettingsBubble:View {
    let selection:WorkspaceSection?
    let choose:(WorkspaceSection)->Void
    var body:some View {
        VStack(spacing:2) {
            ForEach([WorkspaceSection.models,.settings]){item in
                SidebarItem(label:item.rawValue,icon:item.symbol,selected:item==selection,
                            accessory:item==selection ? "checkmark":""){choose(item)}
            }
        }.padding(7).frame(width:188).foregroundStyle(Palette.ink)
    }
}

private extension Job {
    var sessionID:UUID {folder?.id ?? id}
}

struct WorkspaceSidebar:View {
    @EnvironmentObject var store:Workspace
    @State private var hover:UUID?
    @FocusState private var focused:WorkspaceSection?
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                BrandMark(size:29)
                Text("Sodara").font(.system(size:19,weight:.semibold))
            }.padding(.horizontal,8).padding(.top,15).padding(.bottom,20)
            SidebarItem(label:"文档提取",icon:WorkspaceSection.extract.symbol,
                        selected:store.section == .extract && store.selected==nil) {store.newExtraction()}
                .help("新建提取  ⌘N").focused($focused,equals:.extract)
                .accessibilityIdentifier("new-extraction")
            SidebarItem(label:"任务队列",icon:WorkspaceSection.queue.symbol,
                        selected:store.section == .queue && store.queueFolder==nil,count:store.taskCount) {store.showQueue()}
                .focused($focused,equals:.queue).padding(.top,2)
            if !store.jobs.isEmpty {
                HStack {
                    Text("本次会话").font(.system(size:12,weight:.medium))
                    Spacer()
                    Button("清空"){store.clear()}.buttonStyle(.plain).font(.caption)
                }.foregroundStyle(Palette.quiet).padding(.horizontal,12).padding(.top,22).padding(.bottom,8)
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(store.sidebarJobs,id:\.sessionID) {job in
                            if let folder=job.folder {folderRow(folder)}
                            else {sessionRow(job)}
                        }
                    }
                }.frame(maxHeight:.infinity)
            } else {Spacer(minLength:0)}
            VStack(spacing:2) {
                SidebarItem(label:"设置",icon:"gearshape",
                            selected:store.settingsOpen || store.section == .models || store.section == .settings,
                            accessory:"chevron.right") {store.settingsOpen.toggle()}
                    .accessibilityIdentifier("settings-menu")
                    .popover(isPresented:$store.settingsOpen,attachmentAnchor:.rect(.bounds),arrowEdge:.trailing) {
                        SettingsBubble(selection:store.section) { destination in
                            store.settingsOpen=false
                            store.section=destination
                        }
                    }
                SidebarItem(label:"关于 Sodara",icon:WorkspaceSection.about.symbol,
                            selected:store.section == .about) {store.section = .about}
            }.padding(.top,8).padding(.bottom,12)
        }
        .padding(.horizontal,10).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Palette.sidebar.ignoresSafeArea())
        .onMoveCommand { direction in
            if direction == .up && focused == .queue {focused = .extract}
            else if direction == .down && focused == .extract {focused = .queue}
        }
    }

    private func folderRow(_ folder:FolderSession)->some View {
        let batch=store.jobs.filter{$0.folder==folder}
        let selected=(store.section == .queue && store.queueFolder==folder) ||
            (store.section == .extract && batch.contains{$0.id==store.selected})
        return Button {store.showQueue(folder)} label:{
            HStack(spacing:8) {
                Image(systemName:selected ? "folder.fill":"folder").font(.system(size:14))
                Text(folder.name).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:selected ? .medium:.regular))
                Spacer(minLength:0)
                if batch.contains(where:\.dirty) {Circle().fill(.orange).frame(width:6,height:6)}
                Text("\(batch.count)").font(.caption.monospacedDigit()).foregroundStyle(Palette.quiet)
            }.padding(.horizontal,12).frame(height:34)
             .background(selected ? Palette.wash:hover==folder.id ? Palette.hover:Color.clear,in:RoundedRectangle(cornerRadius:9))
             .contentShape(Rectangle())
        }.buttonStyle(.plain).help(folder.name).onHover {inside in
            if inside {hover=folder.id} else if hover==folder.id {hover=nil}
        }.contextMenu {
            Button("批量导出…"){store.requestExport(batch,bulk:true)}.disabled(!batch.contains{!$0.file.pages.isEmpty})
            Button("移除会话"){store.removeFolder(folder)}
        }
    }

    private func sessionRow(_ job:Job)->some View {
        let selected=store.section == .extract && store.selected==job.id
        return Button {store.show(job.id)} label:{
            HStack(spacing:7) {
                if store.busy(job.id) {ProgressView().controlSize(.mini)}
                if !job.failures.isEmpty {Image(systemName:"exclamationmark.circle").foregroundStyle(.orange)}
                Text(job.shortTitle).lineLimit(1).truncationMode(.middle).font(.system(size:13))
                Spacer(minLength:1)
                if job.dirty {Circle().fill(.orange).frame(width:6,height:6)}
            }.padding(.horizontal,12).frame(height:34)
            .background(selected ? Palette.wash:hover==job.id ? Palette.hover:Color.clear,in:RoundedRectangle(cornerRadius:9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(job.shortTitle).onHover {inside in
            if inside {hover=job.id} else if hover==job.id {hover=nil}
        }.contextMenu {
            Button("导出…"){store.requestExport([job])}.disabled(job.file.pages.isEmpty)
            Button("移除"){store.remove(job.id)}
        }
    }
}

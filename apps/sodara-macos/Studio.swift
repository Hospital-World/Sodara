import SwiftUI
import UniformTypeIdentifiers

struct Studio:View {
    @EnvironmentObject var store:Workspace
    @State private var dragging=false
    @State private var sidebarEdge:CGFloat=0
    @State private var split=NavigationSplitViewVisibility.all
    @State private var keyMonitor:Any?
    private var windowTitle:String {
        if store.section == .extract,let i=store.current {return store.jobs[i].file.name}
        if store.section == .queue,let folder=store.queueFolder {return folder.name}
        return store.section?.rawValue ?? "Sodara"
    }
    var body:some View {
        NavigationSplitView(columnVisibility:$split) {
            WorkspaceSidebar()
                .background {
                    GeometryReader { sidebar in
                        Color.clear.onChange(of:sidebar.size.width,initial:true) {_,width in sidebarEdge=width}
                    }
                }
                .navigationSplitViewColumnWidth(min:185,ideal:222,max:310)
        } detail: {
            VStack(spacing:0) {
                switch store.section ?? .extract {
                case .extract:
                    if let i=store.current {
                        let snapshot=store.jobs[i]
                        Review(job:Binding(get:{
                            store.jobs.first(where:{$0.id==snapshot.id}) ?? snapshot
                        },set:{ updated in
                            if let index=store.jobs.firstIndex(where:{$0.id==snapshot.id}) {store.jobs[index]=updated}
                        })).id(snapshot.id)
                    } else {Landing()}
                case .queue: QueueView().id(store.queueFolder?.id)
                case .models: ModelSettings()
                case .settings: Preferences()
                case .about: About()
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
             .background(Palette.surface.ignoresSafeArea())
             .toolbarBackground(Palette.surface,for:.windowToolbar)
             .toolbarBackground(.visible,for:.windowToolbar)
             .navigationTitle(windowTitle)
        }
        .overlay {
            if split != .detailOnly && sidebarEdge>0 {
                GeometryReader { _ in
                    LinearGradient(colors:[Palette.sidebar,Palette.surface],startPoint:.leading,endPoint:.trailing)
                        .frame(width:9)
                        .offset(x:sidebarEdge-4)
                }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .tint(Palette.accent)
        .foregroundStyle(Palette.ink)
        .sheet(item:$store.exportPlan,onDismiss:{store.finishExport()}) {plan in
            ExportPanel(plan:plan).environmentObject(store)
        }
        .overlay {
            if dragging {
                RoundedRectangle(cornerRadius:16).fill(Palette.ink.opacity(0.05)).overlay(RoundedRectangle(cornerRadius:16).stroke(Palette.ink,lineWidth:1.5)).padding(10).allowsHitTesting(false)
            }
        }
        .onDrop(of:[UTType.fileURL,UTType.image],isTargeted:$dragging,perform:store.drop)
        .overlay(alignment:.bottom) {
            if !store.notice.isEmpty {
                Text(store.notice).lineLimit(4).padding(.horizontal,18).padding(.vertical,10)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:12)).shadow(color:.black.opacity(0.12),radius:10)
                    .padding(.bottom,32).onTapGesture {store.notice=""}
            }
        }
        .sheet(isPresented:Binding(get:{!store.pendingInputs.isEmpty},set:{_ in})) {
            PageSelectionHost().environmentObject(store).interactiveDismissDisabled()
        }
        .sheet(item:$store.proposal){change in Comparison(change:change).environmentObject(store)}
        .onAppear {
            guard keyMonitor==nil else {return}
            keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { e in
                if e.modifierFlags.intersection(.deviceIndependentFlagsMask)==[.command],e.charactersIgnoringModifiers=="v",
                   !(NSApp.keyWindow?.firstResponder is NSTextView),NSApp.keyWindow?.attachedSheet==nil {
                    store.paste();return nil
                }
                return e
            }
        }
        .onDisappear {if let m=keyMonitor {NSEvent.removeMonitor(m);keyMonitor=nil}}
    }
}
struct ExtractionOptions:View {
    @EnvironmentObject var store:Workspace
    var manage:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("提取设置").font(.headline)
            Text("整页识别时自动校正文字方向。").font(.callout).foregroundStyle(Palette.quiet)
            HStack {
                Text("增强提取")
                Spacer()
                if store.installed.contains(.enhanced) {
                    Toggle("增强提取",isOn:$store.enhanced).labelsHidden().toggleStyle(.switch).controlSize(.small)
                } else {
                    Text("未安装").font(.callout).foregroundStyle(Palette.quiet)
                }
            }
            Text("适合表格、公式和多栏排版，处理时间较长。").font(.callout).foregroundStyle(Palette.quiet)
            Divider()
            if store.enhanced {
                Text("增强失败或没有文字时，本页自动改用 Small。").foregroundStyle(Palette.quiet)
            } else {
                StandardModelPicker()
                ForceOCRControl().toggleStyle(.switch).controlSize(.small)
            }
            Divider()
            PerformanceControls(compact:true)
            Divider()
            Button("管理模型…",action:manage).buttonStyle(.borderless)
        }.padding(18).frame(width:336,alignment:.leading).foregroundStyle(Palette.ink)
    }
}
struct StandardModelPicker:View {
    @EnvironmentObject var store:Workspace
    var body:some View {
        Picker("标准模型",selection:$store.model) {
            ForEach(Pack.allCases.filter{$0 != .enhanced && store.installed.contains($0)}) {Text($0.label).tag($0)}
        }
    }
}
struct ExtractionSettingsButton:View {
    @EnvironmentObject var store:Workspace
    @State private var open=false
    var body:some View {
        Button {open.toggle()} label:{
            HStack(spacing:7) {
                Image(systemName:"slider.horizontal.3")
                Text("提取设置")
                Text("·").foregroundStyle(Palette.quiet)
                Text(store.enhanced ? "增强提取":store.force ? "按图片重新识别":"自动识别").foregroundStyle(Palette.quiet)
                Image(systemName:"chevron.down").font(.caption).foregroundStyle(Palette.quiet)
            }.font(.system(size:13)).padding(.vertical,7).padding(.horizontal,10)
             .background(open ? Palette.sidebar:Color.clear,in:RoundedRectangle(cornerRadius:8))
             .contentShape(Rectangle())
        }.buttonStyle(.plain)
         .popover(isPresented:$open,arrowEdge:.top) {
            ExtractionOptions {open=false;store.section = .models}.environmentObject(store)
         }
    }
}
struct Landing:View {
    @EnvironmentObject var store:Workspace
    var body:some View {
        VStack(alignment:.leading,spacing:20) {
            Text("提取文档文字").font(.system(size:27,weight:.semibold))
            VStack(spacing:13) {
                Spacer(minLength:8)
                Image(systemName:"doc.viewfinder").font(.system(size:45,weight:.light))
                    .foregroundStyle(Palette.ink).padding(.bottom,4)
                Text("拖放文件或文件夹到这里").font(.system(size:19,weight:.medium))
                Text("PDF、DOCX、JPG、PNG、TIFF、HEIC、BMP、WebP")
                    .font(.system(size:13)).foregroundStyle(Palette.quiet)
                HStack(spacing:10) {
                    Button {store.choose()} label:{Label("选择文件或文件夹",systemImage:"plus")}.buttonStyle(PrimaryAction())
                    Button("粘贴截图  ⌘V"){store.paste()}.buttonStyle(SecondaryAction())
                }.padding(.vertical,6)
                Text("文件夹包含子目录，自动提取全部页面 · 每份最多 50 MB、100 页").font(.callout).foregroundStyle(Palette.quiet)
                Spacer(minLength:8)
            }.frame(maxWidth:.infinity,minHeight:262,maxHeight:326)
                .background(Palette.sidebar.opacity(0.58),in:RoundedRectangle(cornerRadius:21))
                .overlay(RoundedRectangle(cornerRadius:21).strokeBorder(Palette.quiet.opacity(0.38),style:StrokeStyle(lineWidth:1.1,dash:[5,5])))
            ExtractionSettingsButton().frame(maxWidth:.infinity,alignment:.center)
        }.padding(38).frame(maxWidth:818,maxHeight:670)
         .frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.paper)
    }
}

struct QueueView:View {
    @EnvironmentObject var store:Workspace
    @State private var filter:QueueFilter = .all
    @State private var hovered:UUID?
    enum QueueFilter:String,CaseIterable {case all="全部",running="处理中",completed="已完成",other="未完成"}
    private func status(_ job:Job)->QueueFilter {
        if store.busy(job.id) {return .running}
        return !job.failures.isEmpty || job.status=="已取消" || job.file.pages.isEmpty ? .other:.completed
    }
    private var rows:[Job] {store.queueJobs.filter {filter == .all || status($0)==filter}}
    private var canExport:Bool {store.queueJobs.contains{!$0.file.pages.isEmpty}}
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                if store.queueFolder != nil {Image(systemName:"folder").font(.system(size:22))}
                Text(store.queueFolder?.name ?? "任务队列").font(.system(size:25,weight:.semibold))
                    .lineLimit(1).truncationMode(.middle)
                Text("\(store.queueJobs.count)").font(.system(size:13,weight:.medium)).monospacedDigit()
                    .foregroundStyle(Palette.quiet).padding(.horizontal,9).frame(height:23).background(Palette.wash,in:Capsule())
                Spacer()
                ElapsedLabel(timing:.total(store.queueJobs)).font(.callout)
                if canExport {
                    Button("批量导出…"){store.requestExport(store.queueJobs,bulk:true)}.buttonStyle(SecondaryAction())
                }
                if store.queueFolder==nil {
                    Button {store.choose()} label:{Label("添加文件",systemImage:"plus")}.buttonStyle(PrimaryAction())
                }
            }.padding(.top,25).padding(.bottom,19)
            if store.queueJobs.isEmpty {
                emptyQueue
            } else {
                HStack(spacing:4) {
                    ForEach(QueueFilter.allCases,id:\.self){ f in
                        let count = f == .all ? store.queueJobs.count:store.queueJobs.filter{status($0)==f}.count
                        Button {filter=f} label:{
                            Text("\(f.rawValue)  \(count)").font(.system(size:13,weight:f==filter ? .medium:.regular))
                                .monospacedDigit().padding(.horizontal,12).frame(height:29)
                                .foregroundStyle(f==filter ? Palette.ink:Palette.quiet)
                                .background(f==filter ? Palette.wash:Color.clear,in:Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                    let active=store.queueConcurrency
                    if active>0 {
                        Text(active>1 ? "正在并行提取 · \(active) 路":"正在提取 · 1 路")
                            .font(.callout).monospacedDigit().foregroundStyle(Palette.quiet)
                            .help("当前队列中正在提取的页面数，不包含等待和读取文件。")
                    }
                }.padding(.bottom,14)
                Divider()
                if rows.isEmpty {
                    HStack(spacing:12){
                        Text("暂无\(filter.rawValue)的任务").foregroundStyle(Palette.quiet)
                        Button("查看全部"){filter = .all}.buttonStyle(.borderless)
                    }.padding(.top,28).frame(maxWidth:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(rows) {job in
                                row(job)
                                Divider().padding(.leading,55)
                            }
                        }
                    }
                }
            }
        }.padding(.horizontal,28).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
          .background(Palette.paper).onChange(of:store.queueJobs.isEmpty){_,empty in if empty {filter = .all}}
    }
    private var emptyQueue:some View {
        HStack(spacing:16) {
            Image(systemName:"tray.full").font(.system(size:24,weight:.light))
                .frame(width:48,height:48).background(Palette.paper,in:Circle())
            VStack(alignment:.leading,spacing:6) {
                Text("还没有提取任务").font(.system(size:15,weight:.medium))
                Text("拖入文档、文件夹或粘贴截图，即可加入提取队列。").foregroundStyle(Palette.quiet)
            }
            Spacer()
            Button("粘贴截图  ⌘V"){store.paste()}.buttonStyle(SecondaryAction())
        }.padding(20).background(Palette.sidebar,in:RoundedRectangle(cornerRadius:16))
    }
    private func row(_ job:Job)->some View {
        let busy=store.busy(job.id)
        let complete=status(job) == .completed
        let title=store.queueFolder==nil ? job.shortTitle:String(job.shortTitle.split(separator:"/",maxSplits:1).last ?? "")
        return HStack(spacing:12) {
            Button {store.show(job.id)} label:{
                HStack(spacing:12) {
                    Image(systemName:"doc.text").font(.system(size:18,weight:.regular))
                        .frame(width:36,height:40).background(Palette.paper,in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(Palette.edge))
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:6) {
                            Text(title).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                            if job.dirty {Circle().fill(.orange).frame(width:6,height:6).help("有未保存的校对")}
                        }
                        HStack(spacing:8) {
                            Text(job.importError ?? ("\(job.file.pages.count - job.failures.count) 页已提取"+(job.failures.isEmpty ? "":" · \(job.failures.count) 页待重试"))).lineLimit(1).help(job.importError ?? job.shortTitle)
                            ElapsedLabel(timing:job.timing,compact:true)
                        }.font(.system(size:12)).foregroundStyle(Palette.quiet)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(job.shortTitle)
            if busy {
                ExtractionProgress(layout:.queue,status:job.progressStatus,processed:job.processed,total:job.total,running:store.running.contains(job.id))
                    .frame(width:164,alignment:.leading)
                Button("取消"){store.cancel(job.id)}.buttonStyle(SecondaryAction())
            } else {
                Label(job.status,systemImage:complete ? "checkmark.circle":"exclamationmark.circle")
                    .foregroundStyle(complete ? Palette.quiet:Color.orange).font(.callout)
                if !job.failures.isEmpty && job.source.count>0 {
                    Button("重试"){store.retry(job,using:store.pack,failed:true)}.buttonStyle(.borderless)
                }
                Button("查看"){store.show(job.id)}.buttonStyle(SecondaryAction())
            }
            Menu {
                Button("导出…"){store.requestExport([job])}.disabled(job.file.pages.isEmpty)
                Button("移除",role:.destructive){store.remove(job.id)}
            } label:{ Image(systemName:"ellipsis").frame(width:23,height:26).contentShape(Rectangle()) }
              .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).help("更多操作")
        }.padding(.horizontal,8).padding(.vertical,14)
         .background(hovered==job.id ? Palette.sidebar:Color.clear,in:RoundedRectangle(cornerRadius:11))
         .onHover{inside in if inside{hovered=job.id}else if hovered==job.id{hovered=nil}}
    }
}

struct About:View {
    private var buildLabel:String {
        let info=Bundle.main.infoDictionary ?? [:]
        let version=info["CFBundleShortVersionString"] as? String ?? ""
        let channel=(info["SodaraReleaseChannel"] as? String).map { "-" + $0 } ?? ""
        let build=info["CFBundleVersion"] as? String ?? ""
        return version + channel + "  ·  构建 " + build + "  ·  Apple Silicon"
    }
    var body:some View {
        VStack(spacing:14) {
            BrandMark(size:102)
            Text("Sodara").font(.largeTitle.bold())
            Text(buildLabel).foregroundStyle(Palette.quiet)
            Text("文字识别由 PaddleOCR 提供。")
        }
    }
}

struct ForceOCRControl:View {
    @EnvironmentObject var store:Workspace
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Toggle("按图片重新识别",isOn:$store.force)
                .accessibilityHint(Workspace.forceHelp)
            Text(Workspace.forceDescription)
                .font(.callout).foregroundStyle(Palette.quiet)
                .fixedSize(horizontal:false,vertical:true)
        }.help(Workspace.forceHelp)
    }
}

struct PageSelectionHost:View {
    @EnvironmentObject var store:Workspace
    var body:some View {
        if let item=store.pendingInputs.first {
            PageSelectionPanel(item:item).id(item.id)
        }
    }
}

struct PageSelectionPanel:View {
    @EnvironmentObject var store:Workspace
    let item:PageSelection
    @State private var range:String
    init(item:PageSelection) {
        self.item=item
        _range=State(initialValue:item.fullRange)
    }
    private var pages:[Int]? {
        if range.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {return []}
        return try? Workspace.parsePages(range,item.input.count)
    }
    var body:some View {
        let selection=pages
        let selected=Set(selection ?? [])
        let count=item.input.count
        VStack(alignment:.leading,spacing:15) {
            Text("选择提取页码").font(.system(size:21,weight:.semibold))
            HStack {
                Text(item.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("共 \(count) 页").fixedSize().monospacedDigit()
            }.foregroundStyle(Palette.quiet)
            if item.isWord {
                Text(item.input.body(1) == nil ? "内嵌图片按出现顺序编号。":"第 1 项为正文和表格，其余为内嵌图片。")
                    .font(.callout).foregroundStyle(Palette.quiet)
            }
            HStack(spacing:10) {
                Text("页码范围")
                TextField("例如 1,3-5",text:$range).textFieldStyle(.roundedBorder)
                    .controlSize(.large).monospacedDigit()
                Button("全选"){range=item.fullRange}.buttonStyle(.borderless)
                Button("清空"){range=""}.buttonStyle(.borderless)
            }
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:10),spacing:6) {
                    ForEach(1...count,id:\.self) {n in
                        let on=selected.contains(n)
                        Button {
                            var next=selected
                            if on {next.remove(n)} else {next.insert(n)}
                            range=PageSelection.ranges(Array(next))
                        } label:{
                            Text("\(n)").monospacedDigit().frame(maxWidth:.infinity).frame(height:32)
                                .foregroundStyle(on ? Palette.reverse:Palette.ink)
                                .background(on ? Palette.accent:Palette.sidebar,in:RoundedRectangle(cornerRadius:7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("第 \(n) 页")
                         .accessibilityAddTraits(on ? [.isSelected]:[])
                    }
                }.padding(.trailing,10)
            }.frame(height:CGFloat(min(5,(count+9)/10)*38))
            if selection==nil {
                Text("请输入 1 到 \(count) 之间的有效页码，起始页不能大于结束页。").foregroundStyle(.orange)
            } else {
                Text("点击页码切换选择，也可用逗号分隔多个范围。").foregroundStyle(Palette.quiet)
            }
            Divider()
            HStack(spacing:12) {
                Text("已选 \(selected.count) / \(count) 页").monospacedDigit()
                Spacer()
                Button("取消"){store.decide(item,pages:nil)}.keyboardShortcut(.cancelAction)
                Button("开始提取"){if let selection {store.decide(item,pages:selection)}}
                    .buttonStyle(PrimaryAction()).disabled(selected.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:544).foregroundStyle(Palette.ink).background(Palette.surface)
    }
}

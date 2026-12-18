import SwiftUI
import Metal

extension Workspace {
    enum Action {case download,check,ingest(URL),share(URL)}
    func folder(_ title:String) -> URL? {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.canCreateDirectories=true
        panel.prompt=title
        return panel.runModal() == .OK ? panel.url:nil
    }
    func probe() {
        guard !offline,!testing,operation==nil,let file=Pack.tiny.files.first else {return}
        testing=true;message="检测三个源的文件响应…"
        Task {
            let result=await Transfer(.auto,true).probes(file)
            message=result.map { $0.0.rawValue+" "+($0.1<0 ? "不可用":"\($0.1) ms") }.joined(separator:"   ·   ")
            testing=false
        }
    }
    func manage(_ pack:Pack,_ action:Action) {
        guard operation==nil,!testing else {return}
        if case .download=action,offline {notify("仅离线模式已开启，请导入本地包。");return}
        if case .download=action,pack == .enhanced,!cpu,MTLCreateSystemDefaultDevice()==nil {
            notify("未检测到 Metal 设备，请在模型管理的「高级选项」中启用 CPU 兼容模式。");return
        }
        if case .ingest=action,pack.available,taskCount>0 {notify("请等待当前任务结束。");return}
        stopCalibration()
        operation=pack;progress=0;message="正在准备…";discard=false
        let downloader=Transfer(source,fallback),cpuOnly=cpu
        let update:Transfer.Progress = { [weak self] fraction,status in
            await self?.updateProgress(fraction,status)
        }
        transfer=Task.detached(priority:.utility) {
            let report:String
            do {
                switch action {
                case .download:
                    try await downloader.fetch(pack,at:pack.stage,progress:update)
                    await update(1,"正在校验并加载模型…")
                    try Transfer.activate(pack,from:pack.stage,cpu:cpuOnly)
                    report="安装完成，可在「文档提取」的「提取设置」中选择"
                case .check:
                    await update(0,"正在校验文件和加载模型…")
                    try pack.verify(at:pack.location,cpu:cpuOnly)
                    report="文件和加载检查通过"
                case .ingest(let folder):
                    await update(0,"正在核对离线模型包…")
                    try Catalog.ensure(Catalog.cache)
                    let staging=Catalog.cache.appendingPathComponent(UUID().uuidString)
                    defer {try? FileManager.default.removeItem(at:staging)}
                    try Transfer.copy(pack,from:folder,to:staging)
                    try Transfer.activate(pack,from:staging,cpu:cpuOnly)
                    report="离线模型已导入"
                case .share(let folder):
                    await update(0,"正在导出离线包…")
                    let dest=folder.appendingPathComponent("Sodara-"+pack.rawValue+"-"+pack.version)
                    try Transfer.copy(pack,from:pack.location,to:dest)
                    report="已导出 "+dest.lastPathComponent
                }
            } catch {report=Task.isCancelled ? "操作已停止" : error.localizedDescription}
            await self.finish(pack,report)
        }
    }
    func updateProgress(_ fraction:Double,_ text:String) {progress=fraction;message=text}
    func finish(_ pack:Pack,_ result:String) {
        if discard {try? FileManager.default.removeItem(at:pack.stage)}
        installed=Set(Pack.allCases.filter(\.available))
        operation=nil;transfer=nil;message=result;progress=0
        calibrationSkipped.remove(pack);scheduleCalibration()
        notify(result)
    }
    func uninstall(_ pack:Pack) {
        guard pack != .small,taskCount==0,operation==nil,confirm("移除 \(pack.label)？已提取的内容将保留。","移除") else {return}
        stopCalibration()
        defer {scheduleCalibration()}
        do {
            try FileManager.default.removeItem(at:pack.location)
            installed.remove(pack)
            if model==pack {model = .small}
            if pack == .enhanced {enhanced=false}
            message="已移除 "+pack.label
        } catch {notify(error.localizedDescription)}
    }
}

extension Workspace {
    func checkUpdates(_ packs:[Pack]) {
        guard !offline else {return}
        for pack in packs where checking.insert(pack).inserted {
            checks[pack]=nil;checkErrors[pack]=nil
            let preferred=source,allowFallback=fallback
            Task {
                defer {checking.remove(pack)}
                do {checks[pack]=try await ModelUpdates.check(pack,preferred:preferred,fallback:allowFallback)}
                catch {checkErrors[pack]=error.localizedDescription}
            }
        }
    }
}

struct ModelDetails:View {
    @EnvironmentObject var store:Workspace
    @Environment(\.dismiss) private var dismiss
    let pack:Pack
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(pack.label).font(.system(size:20,weight:.semibold))
                Spacer()
                Text(store.installed.contains(pack) ? (pack == .small ? "已内置":"已安装"):"未安装").foregroundStyle(Palette.quiet)
            }
            Text(pack.specification).monospacedDigit().foregroundStyle(Palette.quiet)
            if pack == .enhanced {
                Text("视觉语言模型使用 BF16，部分张量为 FP32。版面分析使用 ONNX，权重以 FP32 为主。").font(.callout)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    ForEach(pack.repositories,id:\.self) {repo in
                        component(repo)
                    }
                }.padding(.trailing,6).textSelection(.enabled)
            }
            if let result=store.checks[pack] {
                Text(result.detail).fixedSize(horizontal:false,vertical:true)
                Text(result.sources+" · "+result.checked.formatted(date:.numeric,time:.shortened)).font(.caption).foregroundStyle(Palette.quiet)
            } else if let error=store.checkErrors[pack] {Text(error).foregroundStyle(.orange)}
            else {Text("版本和 SHA-256 来自随应用发布的清单。检查更新仅核对远端文件，不会替换本地模型。").font(.callout).foregroundStyle(Palette.quiet)}
            HStack {
                Button("查看官方合集 ↗"){NSWorkspace.shared.open(pack.collection)}.disabled(store.offline)
                Button(store.checking.contains(pack) ? "正在检查…":"检查更新"){store.checkUpdates([pack])}
                    .disabled(store.offline || store.checking.contains(pack))
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction).buttonStyle(PrimaryAction())
            }
        }.padding(22).frame(width:640,height:552).background(Palette.paper).foregroundStyle(Palette.ink)
    }
    private func component(_ repo:String)->some View {
        let files=pack.files.filter{$0.repo==repo}
        return VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(pack.role(repo)).fontWeight(.semibold)
                Spacer()
                Button("官方仓库 ↗"){NSWorkspace.shared.open(pack.official(repo))}
                    .buttonStyle(.plain).foregroundStyle(Palette.highlight).disabled(store.offline)
            }
            Text(pack.official(repo).absoluteString).font(.callout)
            Text("版本  "+(files.first?.revision ?? "")).font(.system(size:11,design:.monospaced)).foregroundStyle(Palette.quiet)
            ForEach(files,id:\.name) {file in
                Divider()
                HStack {
                    Text(file.path+" → "+file.name).font(.callout)
                    Spacer()
                    Text(Catalog.size(file.size)).foregroundStyle(Palette.quiet)
                }
                HStack(spacing:6) {
                    Text("SHA-256  "+file.sha256).font(.system(size:11,design:.monospaced)).foregroundStyle(Palette.quiet)
                    Spacer()
                    Button {store.copy(file.sha256)} label:{Image(systemName:"doc.on.doc")}.buttonStyle(.plain).help("复制 SHA-256")
                }
            }
        }.padding(14).background(Palette.sidebar,in:RoundedRectangle(cornerRadius:12))
    }
}

struct ModelRow:View {
    @EnvironmentObject var store:Workspace
    let pack:Pack
    @Binding var details:Pack?
    var body:some View {
        HStack(spacing:13) {
            Image(systemName:pack == .enhanced ? "square.3.layers.3d":"text.viewfinder")
                .font(.system(size:19)).frame(width:38,height:38)
                .background(Palette.sidebar,in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:7) {
                    Button(pack.label){details=pack}.buttonStyle(.plain).font(.system(size:14,weight:.semibold)).help("模型详情")
                    if pack == .small {
                        Text("内置 · 推荐").font(.caption).foregroundStyle(Palette.syntax)
                    } else if store.installed.contains(pack) {
                        Label("已安装",systemImage:"checkmark.circle").font(.caption).foregroundStyle(Palette.syntax)
                    }
                }
                Text(pack.detail).font(.callout).foregroundStyle(Palette.quiet)
                Text(pack.specification).font(.caption.monospacedDigit()).foregroundStyle(Palette.quiet)
                if store.checking.contains(pack) {Text("正在检查更新…").font(.caption)}
                else if let result=store.checks[pack] {
                    Button(result.summary+"  ›"){details=pack}.buttonStyle(.plain).font(.caption)
                        .foregroundStyle(result.changed.isEmpty ? Palette.syntax:Palette.highlight).help(result.detail)
                } else if let error=store.checkErrors[pack] {Text(error).font(.caption).foregroundStyle(.orange)}
            }
            Spacer()
            if store.operation==pack {ProgressView().controlSize(.small)}
            else if store.installed.contains(pack) {
                if store.pack==pack {
                    Label("当前使用",systemImage:"checkmark").font(.callout).foregroundStyle(Palette.quiet)
                        .help("在「文档提取」的「提取设置」中切换模型")
                }
            } else {
                Button(FileManager.default.fileExists(atPath:pack.stage.path) ? "继续下载":"下载"){store.manage(pack,.download)}
                    .buttonStyle(SecondaryAction()).disabled(store.offline || store.operation != nil || store.testing)
            }
            menu
        }.padding(.vertical,5)
    }
    private var menu:some View {
        Menu {
            Button("模型详情…"){details=pack}
            Menu("查看官方模型") {
                ForEach(pack.repositories,id:\.self) {repo in
                    Button(pack.role(repo)+" · "+repo){NSWorkspace.shared.open(pack.official(repo))}
                }
                Divider()
                Button("查看官方合集"){NSWorkspace.shared.open(pack.collection)}
            }.disabled(store.offline)
            Button("检查更新"){store.checkUpdates([pack])}.disabled(store.offline || store.checking.contains(pack))
            Divider()
            Group {
                if store.installed.contains(pack) {
                    Button("校验完整性"){store.manage(pack,.check)}
                    Button("导出离线包…"){if let url=store.folder("导出至此文件夹"){store.manage(pack,.share(url))}}
                }
                if pack != .small {
                    Button("导入离线包…"){if let url=store.folder("选择模型包目录"){store.manage(pack,.ingest(url))}}
                    if store.installed.contains(pack) {
                        Button("重新下载"){store.manage(pack,.download)}.disabled(store.offline || store.taskCount>0)
                        Button("移除模型",role:.destructive){store.uninstall(pack)}.disabled(store.taskCount>0)
                    }
                }
            }.disabled(store.operation != nil || store.testing)
        } label:{Image(systemName:"ellipsis.circle").font(.system(size:16)).frame(width:22,height:26)}
        .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).help("模型详情和更多操作")
    }
}

struct ModelSettings:View {
    @EnvironmentObject private var store:Workspace
    @State private var details:Pack?
    var body:some View {
        Form {
            Section {
                ForEach(Pack.allCases) { pack in ModelRow(pack:pack,details:$details) }
            } header:{
                HStack {
                    Text("模型库")
                    Spacer()
                    Button(store.checking.isEmpty ? "检查全部更新":"正在检查…"){store.checkUpdates(Pack.allCases)}
                        .buttonStyle(.borderless).disabled(store.offline || !store.checking.isEmpty)
                }
            }
            if let pack=store.operation {
                HStack {
                    VStack(alignment:.leading) {
                        Text(pack.label+"  ·  "+store.message).font(.caption)
                        ProgressView(value:store.progress)
                    }
                    if store.progress<1 && store.message.contains(" · ") {Button("暂停"){store.transfer?.cancel()}}
                    Button("取消"){store.discard=true;store.transfer?.cancel()}
                }
            }
            Section("下载设置") {
                Picker("下载源",selection:$store.source) {ForEach(Mirror.allCases){Text($0.rawValue).tag($0)}}
                if store.source != .auto {
                    Toggle("指定源不可用时自动换源",isOn:$store.fallback)
                }
                HStack {
                    Text("可用空间  "+Catalog.size(Catalog.free)).foregroundStyle(Palette.quiet)
                    Spacer()
                    Button("检测网络"){store.probe()}.disabled(store.testing || store.operation != nil)
                }
            }.disabled(store.offline)
            Section {
                DisclosureGroup("高级选项") {
                    Toggle("增强模型使用 CPU 兼容模式",isOn:$store.cpu)
                        .help("无法使用 Metal 加速时开启，识别速度可能较慢。")
                    Button("清理未完成的下载") {
                        if store.confirm("将移除未完成的模型文件，已安装模型不受影响。","清理"){
                            do {if FileManager.default.fileExists(atPath:Catalog.cache.path) {try FileManager.default.removeItem(at:Catalog.cache)}
                                store.notify("已清理下载缓存")
                            }catch {store.notify(error.localizedDescription)}
                        }
                    }.disabled(store.operation != nil)
                }
            }
            if !store.message.isEmpty && store.operation==nil {Text(store.message).textSelection(.enabled)}
            Text(store.offline ? "仅离线模式已开启，可从模型右侧菜单导入离线包。" : "在「文档提取」的「提取设置」中切换模型。仅在主动下载、检测网络、检查更新或打开官网时联网。")
                .font(.callout).foregroundStyle(Palette.quiet)
        }.formStyle(.grouped).scrollContentBackground(.hidden).background(Palette.surface)
        .sheet(item:$details){pack in ModelDetails(pack:pack).environmentObject(store)}
    }
}

struct PerformanceControls:View {
    @EnvironmentObject private var store:Workspace
    var compact=false
    private var limit:Int {store.taskCount>0 ? store.liveLimit:store.baseLimit(store.pack)}
    private var limitLabel:String {store.taskCount>0 ? "当前队列上限":"当前模型上限"}
    var body:some View {
        if compact {
            HStack {
                Text("处理性能")
                Spacer()
                Menu {
                    Picker("处理模式",selection:$store.performance) {
                        ForEach(ProcessingMode.allCases,id:\.self) {Text($0.title).tag($0)}
                    }.pickerStyle(.inline)
                } label:{
                    Text("\(store.performance.title) · \(limit) 路").monospacedDigit()
                }.fixedSize().help("\(limitLabel)为 \(limit) 路，实际路数随任务和负载调整。")
            }
        } else {
            LabeledContent("处理模式") {
                SettingsPopoverPicker(title:"选择处理模式",options:ProcessingMode.allCases,
                    selection:$store.performance,optionTitle:{$0.title},popoverWidth:180)
            }
        }
        if store.performance == .custom {
            Stepper("最多同时处理 \(store.customLanes) 页",value:$store.customLanes,in:1...store.capacity.maximum)
            if compact && store.customLanes>limit {
                Text("\(limitLabel)为 \(limit) 路。").font(.callout).foregroundStyle(Palette.quiet)
            }
        }
        if !compact {
            Text(store.performance.detail).font(.callout).foregroundStyle(Palette.quiet)
            LabeledContent(limitLabel) {
                Text("\(limit) 路").monospacedDigit().foregroundStyle(Palette.quiet)
            }.help("多份文件和多页文档共用并发上限，单页只使用一路。")
        }
    }
}

struct Preferences:View {
    @EnvironmentObject var store:Workspace
    @EnvironmentObject var appearance:AppearanceSettings
    var body:some View {
        Form {
            Section("通用") {
                LabeledContent("外观") {
                    SettingsPopoverPicker(title:"选择外观",options:AppearanceMode.allCases,selection:$appearance.mode,optionTitle:{$0.title},popoverWidth:160)
                }
                Toggle("校对时标出低置信度文字（低于 85%）",isOn:$store.emphasize)
            }
            Section("处理性能") {
                PerformanceControls()
                CalibrationControls()
            }
            Section("导出") {
                Picker("首选格式",selection:$store.format){ForEach(Format.allCases,id:\.self){Text($0.label).tag($0)}}
                HStack {
                    Text("默认位置")
                    Text(store.targetDirectory?.path ?? "导出时选择").foregroundStyle(Palette.quiet).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("选择文件夹…"){if let url=store.folder("设为导出位置"){
                        store.targetDirectory=url;UserDefaults.standard.set(url,forKey:"destination")
                    }}
                }
            }
            Section("隐私") {
                Toggle("仅离线模式",isOn:$store.offline).disabled(store.operation != nil || store.testing || !store.checking.isEmpty)
                Text("识别始终在本机完成。开启后将停用模型下载、更新检查、官网链接和网络检测。")
                    .font(.callout).foregroundStyle(Palette.quiet)
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden).background(Palette.surface)
    }
}

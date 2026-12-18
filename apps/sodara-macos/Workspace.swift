import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct PageSelection:Identifiable {
    let id=UUID()
    let input:Input
    let name:String
    let model:Pack
    let force:Bool
    var fullRange:String {"1-\(input.count)"}
    var isWord:Bool {if case .word=input {return true};return false}
    static func ranges(_ selected:[Int])->String {
        var parts=[String]()
        var remaining=selected.sorted()[...]
        while let first=remaining.popFirst() {
            var last=first
            while remaining.first==last+1 {last+=1;remaining=remaining.dropFirst()}
            parts.append(first==last ? String(first):"\(first)-\(last)")
        }
        return parts.joined(separator:",")
    }
}

struct Job:Identifiable {
    let id = UUID()
    var file:ResultFile
    var source:Input
    var reviewTab=0
    var page=0
    // Session-only orientation. Do not mutate recognized content or exported JSON.
    private(set) var previewAngles=[Int:Int]()
    func angle(for sheet:Sheet)->Int {previewAngles[sheet.number] ?? sheet.rotation}
    mutating func rotatePreview() {
        guard let sheet else {return}
        previewAngles[sheet.number]=(angle(for:sheet)+90)%360
    }
    var status="等待提取"
    // Only pages dispatched to process() count. Opening files, reserving a
    // slot and buffering finished pages do not count as active extraction.
    var activePages=Set<Int>()
    var progressStatus:String {
        if activePages.count>1 {return "正在并行提取 · \(activePages.count) 路"}
        if let n=activePages.first {return "第 \(n) 页 · 1 路"}
        return status
    }
    var timing=ExtractionTime()
    var processed=0
    var total=0
    var dirty=false
    var sheet:Sheet? {file.pages.indices.contains(page) ? file.pages[page] : nil}
    var failures:[Int] {file.pages.filter{$0.error != nil}.map(\.number)}
    var folder:FolderSession?
    var relativeName:String?
    var importError:String?
    var shortTitle:String { relativeName ?? file.name }
}

struct Request {
    var id:UUID
    var pages:[Int]
    var model:Pack
    var force:Bool
    var autoOrient=true
    var rotation=0
    var replacing=false
    var region:CGRect?
    var mode="page"
    var queuedFile:URL?
}
struct Proposal:Identifiable {
    let id=UUID()
    let job:UUID
    let previous:Sheet
    let updated:Sheet
    let insert:Bool
}

final class Extraction {
    private let lock=NSLock()
    private var workers=[Pack:Worker]()
    private var cancelled=false
    func stop() {
        lock.lock()
        cancelled=true
        let active=workers
        workers.removeAll()
        lock.unlock()
        for w in active.values {w.stop()}
    }
    private func check() throws {
        lock.lock();defer {lock.unlock()}
        if cancelled || Task.isCancelled {throw CancellationError()}
    }
    private func read(_ pack:Pack,image:CGImage,mode:String,region:CGRect?,cpu:Bool) throws -> [Segment] {
        try check()
        lock.lock();let existing=workers[pack];lock.unlock()
        let current=try existing ?? Worker(launching:pack.rawValue,pack.location,cpu:cpu)
        lock.lock()
        if cancelled {lock.unlock();current.stop();throw CancellationError()}
        workers[pack]=current
        lock.unlock()
        do {
            if existing==nil {try current.waitUntilReady()}
            let blocks=try current.read(image,mode:mode,region:region)
            try check()
            return blocks
        } catch {
            lock.lock();workers[pack]=nil;lock.unlock()
            current.stop()
            try check()
            throw error
        }
    }

    // Keep the original image and crop for the second attempt. A cancelled
    // session must never start a new model, even if its subprocess just exited.
    static func recognize(_ model:Pack,check:() throws -> Void,
                          attempt:(Pack) throws -> [Segment]) throws -> (Pack,[Segment]) {
        try check()
        do {
            let blocks=try attempt(model)
            if model != .enhanced || blocks.contains(where:{!$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}) {
                return (model,blocks)
            }
        } catch is CancellationError {throw CancellationError()}
        catch {if model != .enhanced {throw error}}
        try check()
        return (.small,try attempt(.small))
    }

    func process(_ n:Int,source:Input,request:Request,cpu:Bool) throws -> Sheet {
        try check()
        let model=request.model
        var result=Sheet(number:n,rotation:request.rotation)
        if let body=source.body(n) {
            result.blocks=body;result.method="Word 正文";return result
        }
        if !request.force,model != .enhanced,request.rotation==0,let layer=source.layer(n) {
            result.blocks=layer;result.method="PDF 文字层"
            if case .pdf(let doc,_)=source,let p=doc.page(at:n-1) {
                let box=p.bounds(for:.cropBox)
                result.width=Int(min(1_000_000,max(0,box.width)));result.height=Int(min(1_000_000,max(0,box.height)))
            }
            return result
        }
        var image=try source.render(n,rotation:request.rotation)
        if request.autoOrient,request.rotation==0,request.region==nil,request.mode=="page" {
            // An inconclusive or failed probe always leaves the original intact.
            if let probe=try? read(.small,image:image,mode:"orientation",region:nil,cpu:cpu),
               let first=probe.first,first.kind=="orientation",
               let angle=Int(first.text),[90,180,270].contains(angle),
               let rotated=try? Input.rotated(image,by:angle) {
                image=rotated
                result.rotation=angle
            }
        }
        result.width=image.width;result.height=image.height
        let (used,blocks)=try Self.recognize(model,check:check) { candidate in
            try read(candidate,image:image,mode:candidate == .enhanced ? request.mode:"page",
                     region:request.region,cpu:cpu)
        }
        try check()
        let fallback=used != model
        result.method=used.label+" · "+used.version+(fallback ? " · 增强失败回退":"")
        result.blocks=blocks
        for i in result.blocks.indices {result.blocks[i].model=result.method}
        if !blocks.contains(where:{!$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}) {
            result.error=fallback ? "增强提取和 Small 均未检测到文字。":"未检测到文字，可旋转原图后重试。"
        }
        return result
    }
}

// A file owns its position in the queue. Every concurrent page has its own
// reader and subprocess session, so no worker pipe or PDFKit reader is shared.
private final class FileRun {
    var request:Request
    var next=0
    var published=0
    var pending=[Int:Sheet]()
    var lanes=[UUID:Extraction]()
    var opening=false
    var cancelled=false
    init(_ request:Request) {self.request=request}
    var hasPage:Bool {!opening && !cancelled && next<request.pages.count}
}

@MainActor
final class Workspace:ObservableObject {
    static let shared=Workspace()
    @Published var section:WorkspaceSection? = .extract
    @Published var settingsOpen=false
    @Published var jobs=[Job]()
    @Published var selected:UUID?
    @Published private(set) var queueFolder:FolderSession?
    var queueJobs:[Job] {
        guard let folder=queueFolder else {return jobs}
        return jobs.filter{$0.folder==folder}
    }
    var queueConcurrency:Int {queueJobs.reduce(0){$0+$1.activePages.count}}
    var sidebarJobs:[Job] {
        var seen=Set<UUID>()
        return jobs.filter{job in
            guard let folder=job.folder else {return true}
            return seen.insert(folder.id).inserted
        }
    }
    func showQueue(_ folder:FolderSession?=nil) {
        queueFolder=folder
        section = .queue
    }
    func removeFolder(_ folder:FolderSession) {
        let batch=jobs.filter{$0.folder==folder}
        if batch.contains(where:{$0.dirty || busy($0.id)}) &&
            !confirm("移除「\(folder.name)」会取消该会话中的任务并丢弃未保存的校对。原文件将保留。","移除会话"){return}
        let ids=Set(batch.map(\.id))
        waiting.removeAll{ids.contains($0.id)}
        for id in running.intersection(ids) {cancel(id)}
        jobs.removeAll{ids.contains($0.id)}
        let reviewing=selected.map{ids.contains($0)} ?? false
        if reviewing {selected=nil}
        if queueFolder==folder || (reviewing && section == .extract) {showQueue()}
    }
    private var importSession=UUID()
    @Published var waiting=[Request]()
    @Published var running=Set<UUID>()
    @Published var proposal:Proposal?
    @Published var exportPlan:ExportPlan?
    var pendingExport:ExportPlan?
    @Published var notice=""
    @Published private(set) var pendingInputs=[PageSelection]()
    static let forceDescription="忽略 PDF 自带文字，适用于乱码、漏字或文字层错误的文档。"
    static let forceHelp=forceDescription+"关闭时优先读取 PDF 自带文字，扫描页仍会自动识别。"
    @Published var operation:Pack?
    @Published var progress=0.0
    @Published var message=""
    @Published var installed=Set(Pack.allCases.filter(\.available))
    @Published var model:Pack {didSet {UserDefaults.standard.set(model.rawValue,forKey:"standard")}}
    @Published var enhanced:Bool {didSet {UserDefaults.standard.set(enhanced,forKey:"enhanced")}}
    @Published var force:Bool {didSet {UserDefaults.standard.set(force,forKey:"forcePDFOCR")}}
    @Published var offline:Bool {didSet {UserDefaults.standard.set(offline,forKey:"offline")}}
    @Published var source:Mirror {didSet {UserDefaults.standard.set(source.rawValue,forKey:"mirror")}}
    @Published var fallback:Bool {didSet {UserDefaults.standard.set(fallback,forKey:"fallback")}}
    @Published var cpu:Bool {didSet {
        UserDefaults.standard.set(cpu,forKey:"cpu")
        if cpu != oldValue {
            stopCalibration();calibrationSkipped.remove(.enhanced);scheduleCalibration()
        }
    }}
    @Published var format:Format {didSet {UserDefaults.standard.set(format.rawValue,forKey:"format")}}
    @Published var targetDirectory:URL?
    @Published var emphasize:Bool {didSet {UserDefaults.standard.set(emphasize,forKey:"mark")}}
    @Published var checking=Set<Pack>()
    @Published var checks=[Pack:ModelUpdate]()
    @Published var checkErrors=[Pack:String]()
    @Published var testing=false
    @Published var speedProfiles=SpeedProfile.read()
    @Published var calibrationStatus=""
    @Published var calibrationRunning=false
    var calibrationTask:Task<Void,Never>?
    var calibrationDelay:Task<Void,Never>?
    var calibrationEnabled=false
    var calibrationSkipped=Set<Pack>()
    var calibrationGeneration=UUID()
    let capacity=ProcessingCapacity.local
    @Published var performance:ProcessingMode {
        didSet {UserDefaults.standard.set(performance.rawValue,forKey:"processingMode");pump()}
    }
    @Published var customLanes:Int {
        didSet {UserDefaults.standard.set(customLanes,forKey:"processingLimit");pump()}
    }
    @Published private(set) var liveLimit=1
    private var load=ProcessingLoad()
    private var monitor:Task<Void,Never>?
    private var runs=[UUID:FileRun]()
    var laneCount:Int {runs.values.reduce(0){$0+$1.lanes.count+($1.opening ? 1:0)}}
    var transfer:Task<Void,Never>?
    private var toastTask:Task<Void,Never>?
    var discard=false

    init() {
        let d=UserDefaults.standard
        performance=ProcessingMode(rawValue:d.string(forKey:"processingMode") ?? "") ?? .smart
        customLanes=min(ProcessingCapacity.local.maximum,max(1,d.object(forKey:"processingLimit") as? Int ?? 2))
        let preferred=Pack(rawValue:d.string(forKey:"standard") ?? "") ?? .small
        model=preferred.available && preferred != .enhanced ? preferred:.small
        enhanced=d.bool(forKey:"enhanced") && Pack.enhanced.available
        force=d.bool(forKey:"forcePDFOCR");offline=d.bool(forKey:"offline")
        source=Mirror(rawValue:d.string(forKey:"mirror") ?? "") ?? .auto
        fallback=d.object(forKey:"fallback") as? Bool ?? true
        cpu=d.bool(forKey:"cpu");emphasize=d.object(forKey:"mark") as? Bool ?? true
        format=Format(rawValue:d.string(forKey:"format") ?? "") ?? .txt
        targetDirectory=d.url(forKey:"destination")
    }
    var current:Int? {jobs.firstIndex{$0.id==selected}}
    var pack:Pack {enhanced ? .enhanced:model}
    var taskCount:Int {waiting.count + running.count}
    func busy(_ id:UUID)->Bool {running.contains(id) || waiting.contains{$0.id==id}}
    func notify(_ text:String) {
        notice=text;toastTask?.cancel()
        toastTask=Task {try? await Task.sleep(for:.seconds(5));if !Task.isCancelled {notice=""}}
    }
    func newExtraction() {
        // Leaving the review is navigation only. The active task and its edits remain in jobs.
        selected=nil
        section = .extract
    }
    func show(_ id:UUID) {
        selected=id;section = .extract
    }
    func confirm(_ text:String,_ action:String)->Bool {
        let alert=NSAlert()
        alert.messageText=text
        alert.addButton(withTitle:"取消");alert.addButton(withTitle:action)
        return alert.runModal() == .alertSecondButtonReturn
    }
    func remove(_ id:UUID) {
        guard let i=jobs.firstIndex(where:{$0.id==id}) else {return}
        if jobs[i].dirty && !confirm("有未保存的校对内容。仍要移除此文件吗？","移除") {return}
        cancel(id)
        let folder=jobs.remove(at:i).folder
        if selected==id {selected=nil}
        if let folder,queueFolder==folder,!jobs.contains(where:{$0.folder==folder}) {queueFolder=nil}
    }
    func clear() {
        guard confirm("清空本次会话？未导出的结果将丢失。","全部清空") else {return}
        queueFolder=nil;importSession=UUID()
        cancelAll();pendingInputs=[];jobs=[];selected=nil;section = .extract
    }
    func choose() {
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true;panel.canChooseDirectories=true;panel.allowedContentTypes=Input.types + [.folder]
        if panel.runModal() == .OK { add(panel.urls) }
    }
    func paste(_ board:NSPasteboard = .general) {
        if let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty {add(urls);return}
        guard let data=board.data(forType:.png) ?? board.data(forType:.tiff) else {notify("请先复制一张图片或截图。");return}
        do {try enqueue(try Input.open(data,ext:"png"),"截图 \(jobs.count+1).png")}
        catch {notify(error.localizedDescription)}
    }
    func drop(_ providers:[NSItemProvider]) -> Bool {
        let valid=providers.filter{$0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) || $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)}
        guard !valid.isEmpty else {return false}
        Task {
            var urls=[URL]()
            for provider in valid {
                let file=provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                let item:Data? = await withCheckedContinuation { c in
                    provider.loadDataRepresentation(forTypeIdentifier:file ? UTType.fileURL.identifier : UTType.image.identifier){d,_ in c.resume(returning:d)}
                }
                guard let data=item else {notify("读取拖放内容失败。");continue}
                if file,let url=URL(dataRepresentation:data,relativeTo:nil) {urls.append(url)}
                else {
                    do {try enqueue(try Input.open(data,ext:"png"),"图片 \(jobs.count+1).png")}
                    catch {notify(error.localizedDescription)}
                }
            }
            if !urls.isEmpty {add(urls)}
        }
        return true
    }
    @discardableResult func add(_ urls:[URL]) -> Task<Void,Never> {
        let generation=importSession,model=pack,forceImages=force
        return Task {
            let list=await Task.detached(priority:.userInitiated) {ImportList.scan(urls)}.value
            guard generation==importSession else {return}
            var failures=list.issues
            if list.folders>0 {
                let batch=list.entries.filter{$0.relativeName != nil}
                if !batch.isEmpty {
                    let additions=batch.map{Job(file:ResultFile(name:$0.url.lastPathComponent),source:.detached,folder:$0.folder,relativeName:$0.relativeName)}
                    jobs.append(contentsOf:additions)
                    waiting.append(contentsOf:zip(additions,batch).map{job,entry in
                        Request(id:job.id,pages:[],model:model,force:forceImages,queuedFile:entry.url)
                    })
                    showQueue(additions.first?.folder)
                    pump()
                    notify("已加入 \(batch.count) 份文档，自动提取全部页面。"+(list.skipped>0 ? "已跳过 \(list.skipped) 个非文档文件。":""))
                } else if failures.isEmpty && list.entries.isEmpty {notify("文件夹内没有支持的文档或图片。")}
            }
            for entry in list.entries where entry.relativeName==nil {
                guard generation==importSession else {return}
                let url=entry.url
                do {
                    let ext=url.pathExtension.lowercased()
                    guard Input.supported.contains(ext) else {throw Issue("格式不支持。")}
                    let bytes=try await Task.detached {try Input.data(url)}.value
                    guard generation==importSession else {return}
                    if ext=="json" {
                        let doc=try ResultFile.load(bytes)
                        let job=Job(file:doc,source:.detached,status:"已打开校对文档",processed:doc.pages.count,total:doc.pages.count)
                        jobs.append(job);show(job.id)
                    } else {
                        var password=""
                        if ext=="pdf",PDFDocument(data:bytes)?.isLocked==true {
                            let alert=NSAlert();let field=NSSecureTextField(frame:NSRect(x:0,y:0,width:260,height:24))
                            alert.messageText="输入 \(url.lastPathComponent) 的打开密码";alert.accessoryView=field
                            alert.addButton(withTitle:"打开");alert.addButton(withTitle:"取消");alert.window.initialFirstResponder=field
                            guard alert.runModal() == .alertFirstButtonReturn else {continue}
                            password=field.stringValue
                        }
                        let pass=password
                        let input=try await Task.detached {try Input.open(bytes,ext:ext,password:pass)}.value
                        guard generation==importSession else {return}
                        try enqueue(input,url.lastPathComponent)
                    }
                } catch { failures.append(url.lastPathComponent+" · "+error.localizedDescription) }
            }
            if !failures.isEmpty {notify(failures.joined(separator:"\n"))}
        }
    }
    func associate(_ i:Int) {
        let panel=NSOpenPanel();panel.allowedContentTypes=Input.types.filter{$0 != .json}
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            let input=try Input.open(Input.data(url),ext:url.pathExtension.lowercased())
            guard input.count >= jobs[i].file.pages.map(\.number).max() ?? 0 else {throw Issue("页数不匹配。")}
            if url.lastPathComponent != jobs[i].file.name && !confirm("所选文件与原件名称不同，请确认是同一份文档。","关联"){return}
            jobs[i].source=input
        }catch {notify(error.localizedDescription)}
    }
    static func parsePages(_ range:String,_ count:Int) throws -> [Int] {
        let value=range.replacingOccurrences(of:"，",with:",").replacingOccurrences(of:"–",with:"-")
            .replacingOccurrences(of:"—",with:"-").trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else {return Array(1...count)}
        var numbers=Set<Int>()
        for part in value.components(separatedBy:",") {
            let ends=part.components(separatedBy:"-").map{$0.trimmingCharacters(in:.whitespaces)}
            guard ends.count<=2,let first=Int(ends.first!),let last=Int(ends.last!),first>=1,last>=first,last<=count else {
                throw Issue("页码须在 1 到 \(count) 之间，例如 1,3-5。")
            }
            numbers.formUnion(first...last)
        }
        return numbers.sorted()
    }
    func enqueue(_ input:Input,_ name:String) throws {
        guard input.count>0 else {throw Issue("文档中没有可提取的内容。")}
        pendingInputs.append(PageSelection(input:input,name:name,model:pack,force:force))
        advanceSingles()
    }
    private func advanceSingles() {
        while let first=pendingInputs.first,first.input.count==1 {
            pendingInputs.removeFirst()
            submit(first,[1])
        }
    }
    func decide(_ item:PageSelection,pages:[Int]?) {
        guard pendingInputs.first?.id==item.id else {return}
        if let pages {
            guard !pages.isEmpty,pages.allSatisfy({(1...item.input.count).contains($0)}) else {return}
            submit(item,pages)
        }
        pendingInputs.removeFirst()
        advanceSingles()
    }
    private func submit(_ item:PageSelection,_ pages:[Int]) {
        let job=Job(file:ResultFile(name:item.name),source:item.input,total:pages.count)
        jobs.append(job);show(job.id)
        waiting.append(Request(id:job.id,pages:pages,model:item.model,force:item.force))
        pump()
    }
    func retry(_ job:Job,using model:Pack,failed:Bool=false,region:CGRect?=nil,mode:String="page") {
        guard let p=job.sheet,!busy(job.id) else {return}
        if !model.available {section = .models;notify("请先在模型管理中安装 \(model.label)。");return}
        let pages=failed ? job.failures:[p.number]
        guard !pages.isEmpty else {return}
        waiting.append(Request(id:job.id,pages:pages,model:model,force:true,autoOrient:false,rotation:job.angle(for:p),
                               replacing:!failed && p.error==nil,region:region,mode:mode))
        pump()
    }
    func cancel(_ id:UUID) {
        waiting.removeAll{$0.id==id}
        if let run=runs[id] {
            run.cancelled=true
            for lane in run.lanes.values {lane.stop()}
        }
        if let i=jobs.firstIndex(where:{$0.id==id}) {
            if let run=runs[id] {
                // Completed pages behind an unfinished earlier page are still useful.
                for index in run.pending.keys.sorted() {
                    if let page=run.pending[index] {publish(page,run:run,index:i)}
                }
                run.pending.removeAll()
            }
            jobs[i].timing.stop()
            jobs[i].activePages.removeAll()
            jobs[i].status="已取消"
        }
        if let run=runs[id],!run.opening,run.lanes.isEmpty {finish(run)}
    }
    func cancelAll() {
        waiting=[]
        for id in running {cancel(id)}
    }

    func baseLimit(_ model:Pack)->Int {
        if performance == .smart,let measured=profile(model) {
            return capacity.limit(model,mode:.custom,requested:measured.lanes,cpu:cpu)
        }
        return capacity.limit(model,mode:performance,requested:customLanes,cpu:cpu)
    }
    var effectiveLimit:Int {
        let ceiling=runs.values.map{baseLimit($0.request.model)}.min() ?? baseLimit(pack)
        return load.adjusted(ceiling,mode:performance)
    }
    private func refreshLoad() {
        load.sample()
        if effectiveLimit != liveLimit {liveLimit=effectiveLimit}
    }

    func pump() {
        guard !runs.isEmpty || !waiting.isEmpty else {
            monitor?.cancel();monitor=nil
            scheduleCalibration()
            return
        }
        if calibrationRunning || calibrationDelay != nil {stopCalibration()}
        refreshLoad()
        if monitor==nil {
            monitor=Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for:.seconds(2))
                    guard !Task.isCancelled,let self else {return}
                    self.pump()
                }
            }
        }
        while laneCount<effectiveLimit || runs.isEmpty {
            // Resume a file suspended by a lower limit before admitting new work.
            if let paused=runs.values.first(where:{$0.hasPage && $0.lanes.isEmpty}) {
                startLane(paused)
                continue
            }
            // Prefer distinct files. Give a single long document any free slots.
            if let next=waiting.first,
               laneCount<load.adjusted(baseLimit(next.model),mode:performance) {
                guard runs[next.id]==nil else {return}
                waiting.removeFirst()
                guard let i=jobs.firstIndex(where:{$0.id==next.id}) else {continue}
                let run=FileRun(next)
                runs[next.id]=run
                running.insert(next.id)
                jobs[i].processed=0;jobs[i].total=next.pages.count
                jobs[i].status="正在读取文档"
                if let url=next.queuedFile {
                    run.opening=true
                    Task {await openQueued(url,run:run)}
                } else {startLane(run)}
            } else {
                let eligible=jobs.compactMap {job -> FileRun? in
                    guard let r=runs[job.id],r.hasPage,
                          job.source.parallelReadable || r.lanes.isEmpty else {return nil}
                    return r
                }
                guard let run=eligible.first(where:{$0.request.id==selected}) ?? eligible.first else {break}
                startLane(run)
            }
        }
        refreshLoad()
    }
    private func openQueued(_ url:URL,run:FileRun) async {
        let id=run.request.id
        do {
            let opened=try await Task.detached(priority:.userInitiated) {try ImportList.open(url)}.value
            guard !run.cancelled,let i=jobs.firstIndex(where:{$0.id==id}) else {
                finish(run);return
            }
            jobs[i].source=opened
            run.request.pages=Array(1...opened.count)
            jobs[i].total=opened.count
            run.opening=false
            startLane(run)
            pump()
        } catch {
            if !run.cancelled,let i=jobs.firstIndex(where:{$0.id==id}) {
                jobs[i].status="无法读取";jobs[i].importError=error.localizedDescription
            }
            finish(run)
        }
    }

    private func startLane(_ run:FileRun) {
        let id=run.request.id
        guard run.hasPage,let i=jobs.firstIndex(where:{$0.id==id}) else {finish(run);return}
        let lane=UUID(),session=Extraction(),input=jobs[i].source
        run.lanes[lane]=session
        jobs[i].status="正在准备页面"
        let initial=run.next
        run.next+=1
        jobs[i].timing.start()
        Task {
            defer {
                session.stop()
                run.lanes[lane]=nil
                if run.lanes.isEmpty && !run.hasPage {finish(run)}
                else {
                    if run.lanes.isEmpty,let i=jobs.firstIndex(where:{$0.id==id}) {
                        jobs[i].timing.stop()
                        jobs[i].status="等待继续"
                    }
                    pump()
                }
            }
            let reader=await Task.detached(priority:.userInitiated) {try? input.independentReader()}.value
            var position=initial
            while !run.cancelled,let index=jobs.firstIndex(where:{$0.id==id}) {
                var request=run.request
                let n=request.pages[position]
                if request.pages.count>1,let previous=jobs[index].file.pages.first(where:{$0.number==n}) {
                    request.rotation=jobs[index].angle(for:previous)
                }
                let options=request,cpuMode=cpu
                jobs[index].activePages.insert(n)
                let page:Sheet
                do {
                    guard let reader else {throw Issue("无法读取页面，请重试。")}
                    page=try await Task.detached(priority:.userInitiated) {
                        try autoreleasepool {try session.process(n,source:reader,request:options,cpu:cpuMode)}
                    }.value
                } catch {page=Sheet(number:n,error:error.localizedDescription)}
                guard !run.cancelled,let current=jobs.firstIndex(where:{$0.id==id}) else {return}
                jobs[current].activePages.remove(n)
                jobs[current].processed+=1
                run.pending[position]=page
                // Only append a contiguous prefix. A slower earlier page must
                // not shift the reviewer's current selection or edits.
                while let ready=run.pending.removeValue(forKey:run.published) {
                    publish(ready,run:run,index:current)
                    run.published+=1
                }
                refreshLoad()
                guard run.hasPage else {return}
                if laneCount>effectiveLimit {return}
                if run.lanes.count>1 && !waiting.isEmpty {return}
                position=run.next
                run.next+=1
            }
        }
    }

    private func publish(_ page:Sheet,run:FileRun,index:Int) {
        let request=run.request
        if let k=jobs[index].file.pages.firstIndex(where:{$0.number==page.number}) {
            if request.replacing {
                if let error=page.error {notify(error)}
                else {proposal=Proposal(job:request.id,previous:jobs[index].file.pages[k],updated:page,insert:request.region != nil)}
            } else {jobs[index].file.pages[k]=page}
        } else {jobs[index].file.pages.append(page)}
    }

    private func finish(_ run:FileRun) {
        let id=run.request.id
        if let i=jobs.firstIndex(where:{$0.id==id}) {
            jobs[i].timing.stop()
            if !run.cancelled && jobs[i].importError==nil {
                jobs[i].status=jobs[i].failures.isEmpty ? "已完成":"\(jobs[i].failures.count) 页待重试"
            }
        }
        runs[id]=nil
        running.remove(id)
        pump()
    }
    func apply(_ change:Proposal) {
        defer {proposal=nil}
        guard let i=jobs.firstIndex(where:{$0.id==change.job}),let k=jobs[i].file.pages.firstIndex(where:{$0.number==change.previous.number}) else {return}
        if change.insert {
            let delta=change.previous.rotation-change.updated.rotation
            let blocks=change.updated.blocks.map{$0.rotated(by:delta)}
            jobs[i].file.pages[k].blocks.append(contentsOf:blocks)
        }
        else {jobs[i].file.pages[k]=change.updated}
        jobs[i].dirty=true
    }
    func copy(_ text:String) {
        NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string)
        notify("已复制 \(text.count) 个字符")
    }
    func export(_ batch:[Job],_ formats:[Format],preserveFolders:Bool=false) {
        do {
            var done=0
            guard batch.contains(where:{!$0.file.pages.isEmpty}) else {throw Issue("还没有可导出的页面。")}
            if formats.count==1,let kind=formats.first,!preserveFolders,batch.count==1,let job=batch.first,kind != .csv || job.file.tables.count<=1 {
                let file=try job.file.payload(kind)[0]
                let panel=NSSavePanel();panel.nameFieldStringValue=job.file.safeName+"."+kind.rawValue
                if let type=UTType(filenameExtension:kind.rawValue) {panel.allowedContentTypes=[type]}
                panel.isExtensionHidden=false
                panel.directoryURL=targetDirectory
                guard panel.runModal() == .OK,let url=panel.url else {return}
                try file.write(to:url,options:.atomic);done=1
            } else {
                let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.canCreateDirectories=true
                panel.directoryURL=targetDirectory
                guard panel.runModal() == .OK,let dir=panel.url else {return}
                done=try BatchWriter.write(batch,formats,into:dir,preserveFolders:preserveFolders)
            }
            if formats.contains(.json) {for i in jobs.indices where batch.contains(where:{$0.id==jobs[i].id}) {jobs[i].dirty=false}}
            let detail=formats.count>1 ? " · \(formats.count) 种格式":""
            notify("已导出 \(done) 份文档"+detail+(done<batch.count ? "，跳过 \(batch.count-done) 份无可导出内容的文档":""))
        } catch {notify(error.localizedDescription)}
    }
}

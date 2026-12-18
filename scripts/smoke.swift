import SwiftUI
import Foundation
import AppKit
import PDFKit

@main
struct Smoke {
    static func require(_ ok:Bool,_ description:String) throws {
        if !ok {throw Issue("FAIL "+description)}
        print("PASS",description)
    }
    @MainActor static func main() async {
        do {try await run()} catch {print("FAIL",error.localizedDescription);exit(1)}
    }
    @MainActor static func run() async throws {
        setbuf(stdout,nil)
        signal(SIGPIPE,SIG_IGN)
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        let args=CommandLine.arguments
        if args.contains("--model-updates") {
            for source in [Mirror.hub,.scope,.mirror] {
                for pack in Pack.allCases {
                    do {
                        let result=try await ModelUpdates.check(pack,preferred:source,fallback:false)
                        print(source.rawValue,pack.label,result.summary,result.changed)
                    } catch {print("ERROR",source.rawValue,pack.label,error.localizedDescription)}
                }
            }
            return
        }
        if args.contains("--review") {
            _=NSApplication.shared
            let source=try Input.open(Input.data(root.appendingPathComponent("test.pdf")),ext:"pdf")
            let store=Workspace.shared, appearance=AppearanceSettings()
            try store.enqueue(source,"示例文档.pdf")
            guard let firstDocument=store.pendingInputs.first else {throw Issue("多页文件未等待确认")}
            try require(firstDocument.fullRange=="1-2" && store.taskCount==0,"两页默认全选且确认前不识别")
            store.decide(firstDocument,pages:[1,2])
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            guard let page=store.jobs.first?.sheet,page.blocks.count>=5 else {throw Issue("无识别结果")}
            var doc=store.jobs[0].file
            let text="校对数据 01 & <内文> 🫧\n中文二行"
            doc.pages[0].blocks[0].edit(text)
            doc.pages[0].blocks[1].edit(text)
            doc.pages[0].blocks.append(Segment("<fcel>名称<fcel>编号<nl><fcel>=2+1<fcel>0012<nl>",kind:"table"))
            let json=try PageJSON(name:doc.name,page:doc.pages[0])
            let recovered=try ResultFile.load(Data(json.string.utf8))
            try require(recovered.pages[0].blocks[0].text==text && recovered.tables==doc.tables,"JSON 预览可回读，表格和多行中文保留")
            for (i,span) in json.entries.enumerated() {
                try require(json.block(at:span.text.location+1)==doc.pages[0].blocks[i].id,"定位文字块 \(i+1)")
            }
            let dir=root.appendingPathComponent("formats")
            try Catalog.ensure(dir)
            for kind in Format.allCases {
                let data=try doc.payload(kind)[0]
                try data.write(to:dir.appendingPathComponent("example."+kind.rawValue))
                try require(data.count>10,"生成 "+kind.label)
                if kind == .jsonl {
                    let rows=try data.split(separator:10).map{try ResultFile.load(Data($0))}
                    try require(rows.count==2 && rows[1].pages[0].number==2,"JSONL 分页")
                }
                if kind == .pdf {
                    let pdf=PDFDocument(data:data)
                    try require(pdf?.pageCount==2 && pdf?.string?.contains("校对数据")==true,"PDF 搜索与分页")
                }
                if kind == .docx {
                    let body=try WordBody(data:data)
                    try require(body.blocks.contains{$0.text.contains("校对数据")} && body.blocks.contains{$0.grid?.count==2},"Word 中文及表格回读")
                }
            }
            let long=ResultFile(name:"long",pages:[Sheet(number:1,blocks:[Segment(String(repeating:"校对文字\n",count:140)+"结束标记")])])
            let pdf=PDFDocument(data:try long.readingPDF())
            try require((pdf?.pageCount ?? 0)>2 && pdf?.string?.contains("结束标记")==true,"长文本 PDF 自动分页")
            func find(_ view:NSView)->LinkedTextView? {
                if let v=view as? LinkedTextView {return v}
                for child in view.subviews {if let found=find(child){return found}}
                return nil
            }
            func capture<V:View>(_ rootView:V,_ name:String,_ width:Int=1170,_ height:Int=750) async throws {
                let hosting=NSHostingView(rootView:rootView.environmentObject(store).environmentObject(appearance))
                let rect=NSRect(x:0,y:0,width:width,height:height)
                let window=NSWindow(contentRect:rect,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
                window.contentView=hosting;window.setContentSize(rect.size);window.center();window.orderBack(nil)
                try await Task.sleep(for:.milliseconds(600))
                hosting.layoutSubtreeIfNeeded()
                if name=="ui-popover" {
                    let before=Set(NSApp.windows.map(\.windowNumber))
                    store.settingsOpen=true
                    try await Task.sleep(for:.milliseconds(500))
                    let bubbles=NSApp.windows.filter{!before.contains($0.windowNumber) && $0.isVisible && $0.frame.width>130 && $0.frame.width<285}
                    print("Popover frames", window.frame, bubbles.map(\.frame))
                    if let bubble=bubbles.first,let contents=bubble.contentView {
                        try require(bubble.frame.minX > window.frame.minX+145,"设置气泡位于侧边栏右侧")
                        if let image=contents.bitmapImageRepForCachingDisplay(in:contents.bounds) {
                            contents.cacheDisplay(in:contents.bounds,to:image)
                            try image.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("bubble.png"))
                        }
                    }
                    store.settingsOpen=false
                }
                if name=="ui-json" {
                    guard let view=find(hosting),let entry=view.document?.entries[1] else {throw Issue("未建立联动视图")}
                    try require(view.highlighted?.id==page.blocks[0].id,"进入 JSON 后首块选中")
                    view.selectBlock?(entry.id)
                    try await Task.sleep(for:.milliseconds(250))
                    try require(view.highlighted?.id==page.blocks[1].id,"JSON 点击反馈和选中 ID 联动")
                }
                let rep=hosting.bitmapImageRepForCachingDisplay(in:hosting.bounds)!
                hosting.cacheDisplay(in:hosting.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name+".png"))
                window.orderOut(nil)
            }
            let textSource=try Input.open(Input.data(root.appendingPathComponent("layer.pdf")),ext:"pdf")
            let engine=Extraction()
            let standard=try engine.process(1,source:textSource,request:Request(id:UUID(),pages:[1],model:.small,force:false),cpu:false)
            let forced=try engine.process(1,source:textSource,request:Request(id:UUID(),pages:[1],model:.small,force:true),cpu:false)
            try require(standard.method=="PDF 文字层" && forced.method.contains("Small"),"按图片重新识别 跳过可用文字层")
            engine.stop()
            let longPDF=PDFDocument()
            for i in 0..<36 {longPDF.insert(PDFPage(),at:i)}
            let host=NSHostingView(rootView:Studio().environmentObject(store).environmentObject(appearance))
            let shell=NSWindow(contentRect:NSRect(x:0,y:0,width:1120,height:750),styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
            shell.contentView=host;shell.center();shell.orderBack(nil)
            try await Task.sleep(for:.milliseconds(300))
            try store.enqueue(.pdf(longPDF),"长文档.pdf")
            try store.enqueue(source,"两页扫描件.pdf")
            try await Task.sleep(for:.milliseconds(600))
            try require(shell.attachedSheet != nil,"多页导入自动弹窗")
            let choice=store.pendingInputs[0]
            try require(choice.fullRange=="1-36" && store.pendingInputs.count==2,"批量独立选页")
            try await capture(PageSelectionPanel(item:choice),"ui-pages",544,440)
            store.decide(choice,pages:nil)
            try require(store.pendingInputs.first?.fullRange=="1-2","取消仅跳过当前文件")
            try await Task.sleep(for:.milliseconds(350))
            try require(shell.attachedSheet != nil,"批量下一份保持弹窗")
            store.decide(store.pendingInputs[0],pages:try Workspace.parsePages("2",2))
            try await Task.sleep(for:.milliseconds(500))
            try require(shell.attachedSheet==nil,"选页完成后关闭弹窗")
            shell.orderOut(nil)
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.jobs.count==2 && store.jobs[1].file.pages.map(\.number)==[2],"仅识别指定页并保留原页码")
            store.remove(store.jobs[1].id)
            store.show(store.jobs[0].id)
            try require(PageSelection.ranges([1,3,4,5,8])=="1,3-5,8","不连续页码")
            try require((try? Workspace.parsePages("4-2",5))==nil && (try? Workspace.parsePages("0,6",5))==nil,"拦截倒序和越界")
            store.jobs[0].reviewTab=2
            let plan=ExportPlan(store.jobs,preferred:.txt)
            try require(plan.suggested == .json,"JSON 页优先导出结构化 JSON")
            try require(!store.jobs[0].dirty,"未修改文本时不标记为已编辑")
            let unchanged=try store.jobs[0].file.payload(.json)
            try require(page.displayMethod=="PP-OCRv6 Small" && page.method.contains(" · "),"校对界面隐藏版本，原始记录保留版本")
            store.jobs[0].rotatePreview()
            try require(store.jobs[0].angle(for:page)==90 && store.jobs[0].angle(for:store.jobs[0].file.pages[1])==0,"旋转只改变当前页")
            try require(store.proposal==nil && store.taskCount==0 && !store.jobs[0].dirty,"旋转不会重跑或请求替换")
            try require(try store.jobs[0].file.payload(.json)==unchanged,"旋转保持 JSON 完全不变")
            let rect=page.blocks[0].bounds!
            let turned=page.blocks[0].rotated(by:90).bounds!
            try require(abs(turned.minX-(1-rect.maxY))<0.00001 && abs(turned.minY-rect.minX)<0.00001,"文字框同步旋转")
            try await capture(Studio(),"ui-rotated")
            for _ in 0..<3 {store.jobs[0].rotatePreview()}
            try require(store.jobs[0].angle(for:page)==0,"旋转四次回到原方向")
            try await capture(Studio(),"ui-json")
            try await capture(ExportPanel(plan:plan),"ui-export",646,524)
            store.jobs[0].reviewTab=0
            var timer=ExtractionTime()
            timer.start(at:2);timer.stop(at:4);timer.start(at:14)
            try require(timer.value(at:15)==3,"重试累计耗时且忽略等待间隔")
            timer.stop(at:17)
            try require(timer.value(at:99)==5 && ExtractionTime.display(60)=="1 分 0 秒" && ExtractionTime.display(3602)=="1 小时 0 分 2 秒","计时停止及分秒换算")
            try require(store.jobs[0].timing.elapsed>0 && store.jobs[0].timing.started==nil,"单文件提取完成后停止计时")
            try await capture(Studio(),"ui-result",960,630)
            let id=store.jobs[0].id
            store.jobs[0].page=1
            store.jobs[0].file.pages[1].blocks[0].edit("保留的第二页校对")
            store.jobs[0].dirty=true
            store.newExtraction()
            try require(store.current==nil && store.section == .extract,"文档提取打开空白导入页")
            try require(store.jobs[0].id==id && store.jobs[0].dirty && store.jobs[0].file.pages.count==2,"保留未保存会话")
            try await capture(Studio(),"ui-start")
            store.show(id)
            try require(store.current==0 && store.jobs[0].file.pages[0].text==page.text,"重新打开会话")
            try require(store.jobs[0].page==1 && store.jobs[0].sheet?.blocks.first?.text=="保留的第二页校对","恢复第二页校对内容")
            store.jobs[0].dirty=false
            store.section = .queue
            try await capture(Studio(),"ui-queue")
            let saved=store.jobs[0]
            store.show(id)
            store.running=[id]
            store.jobs[0].total=5
            store.jobs[0].status="正在提取第 3 页"
            try await capture(Studio(),"ui-progress",960,630)
            store.section = .queue
            try await capture(Studio(),"ui-progress-queue",960,630)
            store.show(id)
            store.jobs[0].file.pages=[]
            store.jobs[0].processed=0
            store.jobs[0].status="正在提取第 1 页"
            try await capture(Studio(),"ui-progress-start",960,630)
            store.running=[]
            store.jobs[0]=saved
            store.section = .queue
            store.remove(id)
            try await capture(Studio(),"ui-empty-queue",950,630)
            store.newExtraction()
            try await capture(Studio(),"ui-home")
            try await capture(ExtractionOptions {},"ui-options",336,420)
            try await capture(Studio(),"ui-popover")
            try await capture(SettingsBubble(selection:nil){_ in},"ui-menu",188,92)
            store.section = .models
            try await capture(Studio(),"ui-models")
            try await capture(ModelDetails(pack:.enhanced),"ui-model-detail",640,552)
            try require(Pack.allCases.allSatisfy{$0.repositories.count==2 && $0.files.count==4},"四个模型包各有两个官方仓库、四个组件文件")
            guard let artifact=Pack.small.files.first else {throw Issue("缺少 Small 清单")}
            let stub=Data("{\"siblings\":[{\"rfilename\":\"inference.onnx\",\"lfs\":{\"sha256\":\"\(artifact.sha256)\"}}]}".utf8)
            let same=try ModelUpdates.compare(stub,files:[artifact],source:.hub)
            try require(same.isEmpty,"无关提交不误报更新")
            let changed=Data(String(decoding:stub,as:UTF8.self).replacingOccurrences(of:artifact.sha256,with:String(repeating:"a",count:64)).utf8)
            let diff=try ModelUpdates.compare(changed,files:[artifact],source:.mirror)
            try require(diff.count==1 && diff.first?.hasSuffix(artifact.path)==true,"准确报告模型文件变化")
            try require((try? ModelUpdates.compare(stub,files:Pack.small.files,source:.hub))==nil,"缺失组件时不报告已是最新")
            let previousOffline=store.offline
            store.offline=true
            store.checkUpdates(Pack.allCases)
            try require(store.checking.isEmpty,"离线模式阻止检查更新")
            store.offline=previousOffline

            store.section = .settings
            try await capture(Studio(),"ui-preferences")
            store.section = .about
            try await capture(Studio(),"ui-about",960,630)
            let fm=FileManager.default
            let folder=root.appendingPathComponent("批量测试",isDirectory:true)
            let nested=folder.appendingPathComponent("子目录",isDirectory:true)
            let hidden=folder.appendingPathComponent(".hidden",isDirectory:true)
            for dir in [nested,hidden] {try fm.createDirectory(at:dir,withIntermediateDirectories:true)}
            for (fixture,target) in [("layer.pdf","文档.PDF"),("test.png","图.png"),("text.docx","正文.docx"),("layer.pdf","子目录/文档.PDF"),("test.png",".hidden/图.png"),("pages.tiff","子目录/扫描.tiff"),("text.docx","~$正文.docx")] {
                try Data(contentsOf:root.appendingPathComponent(fixture)).write(to:folder.appendingPathComponent(target))
            }
            for name in ["0损坏.pdf","备注.txt","结果.json"] {try Data("bad".utf8).write(to:folder.appendingPathComponent(name))}
            let link=folder.appendingPathComponent("循环")
            if !fm.fileExists(atPath:link.path) {try fm.createSymbolicLink(at:link,withDestinationURL:folder)}
            let list=ImportList.scan([folder,nested,folder.appendingPathComponent("图.png")])
            try require(list.entries.count==6 && list.issues.isEmpty,"递归扫描、去重、跳过隐藏目录、链接、临时文件及非原件")
            let provider=NSItemProvider(object:folder as NSURL)
            try require(store.drop([provider]),"接收文件夹拖放")
            for _ in 0..<100 where store.jobs.isEmpty {try await Task.sleep(for:.milliseconds(50))}
            try require(store.jobs.count==6 && store.section == .queue,"文件夹直接进入任务队列")
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.pendingInputs.isEmpty && store.jobs.filter{$0.importError != nil}.count==1,"损坏文件单独标记，不弹选页框")
            let good=store.jobs.filter{$0.importError==nil}
            try require(good.count==5 && good.allSatisfy{$0.status=="已完成" && $0.processed==$0.source.count && $0.processed>0},"PDF、PNG、Word、多页 TIFF 全页完成")
            try require(Set(good.filter{$0.file.name=="文档.PDF"}.map(\.shortTitle)).count==2,"同名文件显示相对路径")
            guard let group=store.queueFolder else {throw Issue("文件夹会话未选中")}
            try require(store.sidebarJobs.count==1 && group.name==folder.lastPathComponent && store.queueJobs.count==6,"单个文件夹在侧栏只有一个会话")
            let duration=ExtractionTime.total(store.queueJobs)
            try require(duration.started==nil && duration.elapsed>0 && duration.elapsed<=good.reduce(0){$0+$1.timing.elapsed} + 0.0001 && duration.elapsed >= (good.map{$0.timing.elapsed}.max() ?? 0),"文件夹按重叠区间合并耗时，跳过无法读取的原件")
            try await capture(Studio(),"ui-folders")
            store.show(good[0].id)
            try await capture(Studio(),"ui-folder-review",960,630)
            store.showQueue(group)
            await store.add([folder]).value
            guard let second=store.queueFolder else {throw Issue("第二次导入未生成会话")}
            try require(second != group && store.sidebarJobs.count==2 && store.queueJobs.count==6,"重复导入同名文件夹时分开显示")
            store.showQueue()
            try require(store.queueJobs.count==12,"全局队列仍显示全部文档")
            store.showQueue(group)
            try require(ExtractionTime.total(store.queueJobs).elapsed==duration.elapsed,"另一个会话运行时原文件夹时间保持不变")
            let scoped=ExportPlan(store.queueJobs.filter{!$0.file.pages.isEmpty},preferred:.txt)
            try require(Set(scoped.jobs)==Set(good.map(\.id)),"导出仅包含当前文件夹的有效结果")
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            let destination=root.appendingPathComponent("导出验证-"+UUID().uuidString)
            try fm.createDirectory(at:destination,withIntermediateDirectories:true)
            let count=try BatchWriter.write(good,[.txt],into:destination,preserveFolders:true)
            let firstRoot=destination.appendingPathComponent(group.name)
            try require(count==5 && good.allSatisfy{job in
                let expected=destination.appendingPathComponent(job.shortTitle).deletingPathExtension().appendingPathExtension("txt")
                return (try? Data(contentsOf:expected)) == (try? job.file.payload(.txt).first)
            },"按原目录保存五个 TXT，跨子目录同名文件内容一致")
            var single=good[0]
            let stem=String(repeating:"案",count:78)+".v2"
            single.file.name=stem+".PNG"
            single.relativeName=group.name+"/甲/乙/"+single.file.name
            try require(ExportPlan([single],preferred:.json,bulk:true).preserveFolders && !ExportPlan([single],preferred:.json).preserveFolders,"只有一个结果时也保留文件夹，单独导出仍走保存面板")
            _=try BatchWriter.write([single],[.json],into:destination,preserveFolders:true)
            let nestedJSON=destination.appendingPathComponent(group.name+" (2)/甲/乙/"+stem+".json")
            let roundTrip=try ResultFile.load(Data(contentsOf:nestedJSON))
            try require(roundTrip.name==single.file.name && fm.fileExists(atPath:firstRoot.path),"多层路径、长中文多点文件名、重复导出不覆盖")
            var twin=single
            twin.file.name=stem+".pdf"
            twin.relativeName=group.name+"/甲/乙/"+twin.file.name
            _=try BatchWriter.write([single,twin],[.txt],into:destination,preserveFolders:true)
            let collision=destination.appendingPathComponent(group.name+" (3)/甲/乙/")
            try require([".txt"," (2).txt"].allSatisfy{fm.fileExists(atPath:collision.appendingPathComponent(stem+$0).path)},"同目录不同后缀的同名原件均保留")
            single.relativeName=group.name+"/../"+single.file.name
            try require((try? BatchWriter.write([single],[.txt],into:destination,preserveFolders:true))==nil,"拒绝越界路径")
            var multi=ExportPlan(good,preferred:.txt,bulk:true)
            multi.select(.txt)
            try require(multi.formats.isEmpty,"批量格式可取消勾选")
            multi.select(.txt);multi.select(.json);multi.select(.md)
            try require(multi.formats == [.txt,.json,.md],"同时选择 TXT、JSON、Markdown")
            var individual=ExportPlan([good[0]],preferred:.txt)
            individual.select(.json);individual.select(.md)
            try require(individual.formats == [.md],"单份导出仍为单选")
            let multiDir=destination.appendingPathComponent("多格式")
            try fm.createDirectory(at:multiDir,withIntermediateDirectories:true)
            let exported=try BatchWriter.write(good,multi.formats,into:multiDir,preserveFolders:multi.preserveFolders)
            let top=try fm.contentsOfDirectory(atPath:multiDir.path)
            try require(exported==good.count && top==[group.name],"多种格式共用同一顶层文件夹")
            for job in good {
                let path=multiDir.appendingPathComponent(job.shortTitle).deletingPathExtension()
                for format in multi.formats {
                    let data=try Data(contentsOf:path.appendingPathExtension(format.rawValue))
                    let expected=try job.file.payload(format)[0]
                    try require(data==expected,"核对 \(job.shortTitle) 的 \(format.label) 内容和路径")
                }
            }
            try await capture(ExportPanel(plan:multi),"ui-bulk-export",646,524)
            store.removeFolder(group)
            try require(store.jobs.count==6 && store.jobs.allSatisfy{$0.folder==second},"整组移除不影响其他会话")
            store.removeFolder(second)

            print("ALL PASSED")
            return
        }
        if args.contains("--network") {
            for source in [Mirror.scope,.hub,.mirror] {
                let transfer=Transfer(source,false)
                let dest=root.appendingPathComponent("fetch-"+source.rawValue)
                try await transfer.fetch(.tiny,at:dest){_,_ in }
                try Pack.tiny.verify(at:dest)
                try require(true,"下载与校验 "+source.rawValue)
            }
            let id=UUID().uuidString
            let stage=root.appendingPathComponent("faults-"+id)
            try Catalog.ensure(stage)
            let valid=root.appendingPathComponent("fetch-"+Mirror.scope.rawValue)
            let original=try Data(contentsOf:valid.appendingPathComponent("det.onnx"))
            try original.prefix(32117).write(to:stage.appendingPathComponent("det.onnx.part"))
            let urls=Transfer(.scope,true) {host,file in
                if host == .scope { return host.url(file).appendingPathExtension("unavailable") }
                return host.url(file)
            }
            try await urls.fetch(.tiny,at:stage){_,s in print(s)}
            try Pack.tiny.verify(at:stage)
            try require(true,"断点续传与单源故障")
            let install=root.appendingPathComponent("installation-"+id)
            try Transfer.activate(.tiny,from:stage,cpu:false,into:install)
            try Transfer.copy(.tiny,from:valid,to:stage)
            try Data(repeating:0,count:original.count).write(to:stage.appendingPathComponent("det.onnx"))
            do {
                try Transfer.activate(.tiny,from:stage,cpu:false,into:install)
                throw Issue("FAIL 损坏模型被接受")
            } catch {try require(error.localizedDescription.contains("校验失败"),"拒绝错误哈希")}
            try Pack.tiny.verify(at:install.appendingPathComponent("tiny"))
            try original.write(to:stage.appendingPathComponent("det.onnx"))
            try Transfer.activate(.tiny,from:stage,cpu:false,into:install)
            try Pack.tiny.verify(at:install.appendingPathComponent("tiny"))
            try require(true,"离线复制、替换、旧版保护")
            return
        }
        do {
            try await Transfer(.auto,true).fetch(.tiny,at:root,availableSpace:0){_,_ in}
            throw Issue("没有阻止空间不足的下载")
        } catch {try require(error.localizedDescription.contains("空间不足"),"磁盘空间不足")}
        try Pack.small.verify(at:Pack.small.location)
        let engine=Extraction()
        let request=Request(id:UUID(),pages:[1],model:.small,force:false)
        for (name,count,contains) in [("test.png",1,"本地文档识别测试"),("test.pdf",2,"1,280.50"),("text.docx",1,"本地文档提取验证"),("layer.pdf",1,"88888"),("pages.tiff",2,"OCR-2026"),("grid.docx",2,"金额"),("mixed.pdf",2,"提取"),("test.heic",1,"文档"),("test.webp",1,"文档"),("test.jpg",1,"文档")] {
            let url=root.appendingPathComponent(name)
            let src=try Input.open(Input.data(url),ext:url.pathExtension)
            try require(src.count==count,name+" 页数")
            var doc=ResultFile(name:name)
            for n in 1...src.count {
                let page=try engine.process(n,source:src,request:request,cpu:false)
                print(page.method,page.text.prefix(110))
                try require(!page.blocks.isEmpty,name+" 非空")
                doc.pages.append(page)
            }
            try require(doc.text.contains(contains),name+" 文字")
            if name=="grid.docx" {try require(doc.tables.first?.first?.last=="金额", "Word 表格结构")}
            if name=="mixed.pdf" {try require(doc.pages[0].method=="PDF 文字层" && doc.pages[1].method.contains("Small"),"混合页")}
            let edited="经校对"
            doc.pages[0].blocks[0].edit(edited)
            let loaded=try ResultFile.load(doc.payload(.json)[0])
            try require(loaded.text.contains(edited) && loaded.pages[0].blocks[0].original != edited,"JSON 校对回读")
        }
        let grid=Segment("<fcel>名称<fcEl>数量<nl><fcel>测试<fcel>=2+1<nl>".replacingOccurrences(of:"fcEl",with:"fcel"),kind:"table")
        let doc=ResultFile(name:"测试.pdf",pages:[Sheet(number:1,blocks:[grid])])
        try require(doc.markdown.contains("| 名称 | 数量 |") && String(decoding:try doc.payload(.csv)[0],as:UTF8.self).contains("'=2+1"),"Markdown、CSV")
        try require(try Workspace.parsePages("2,1-3",3)==[1,2,3],"页码范围")
        let tmp=root.appendingPathComponent("export-"+UUID().uuidString)
        try Catalog.ensure(tmp)
        try doc.write(.txt,into:tmp);try doc.write(.txt,into:tmp)
        try require(try FileManager.default.contentsOfDirectory(atPath:tmp.path).count==2,"同名文件保留")
        try require((try? Input.open(Data("bad".utf8),ext:"docx"))==nil,"损坏 DOCX")
        try require((try? Input.open(Data("bad".utf8),ext:"png"))==nil,"损坏图片")
        if args.contains("--models") {
            for pack in [Pack.tiny,.medium,.enhanced] {
                let dest=root.deletingLastPathComponent().appendingPathComponent("cache/"+pack.rawValue)
                try pack.verify(at:dest,load:false)
                let worker=try Worker(pack.rawValue,dest,cpu:args.contains("--cpu"))
                let cases=pack == .enhanced ? ["test","columns","table","formula"]:["test"]
                for name in cases {
                    let src=try Input.open(Input.data(root.appendingPathComponent(name+".png")),ext:"png")
                    let blocks=try worker.read(src.render(1))
                    let text=blocks.map(\.text).joined(separator:"\n")
                    print(pack.rawValue,name,text.prefix(140))
                    if name=="test" {try require(text.contains("本地文档识别测试"),pack.label)}
                    if name=="columns" {try require((1...5).allSatisfy{n in ["左栏文档内容","右栏测试信息"].allSatisfy {text.components(separatedBy:$0+String(n)).count==2}},"双栏去重")}
                    if name=="table" {try require(blocks.first?.grid?.count==3,"VL 表格结构")}
                    if name=="formula" {try require(text.contains("123") && blocks.first?.kind=="formula","VL 公式")}
                }
                worker.stop()
            }
        }
        if args.contains("--windows") {
            _=NSApplication.shared
            let store=Workspace.shared,appearance=AppearanceSettings()
            let url=root.appendingPathComponent("test.pdf")
            let input=try Input.open(Input.data(url),ext:"pdf")
            func capture(_ name:String) async throws {
                let hosting=NSHostingView(rootView:Studio().environmentObject(store).environmentObject(appearance))
                let rect=NSRect(x:0,y:0,width:1170,height:750)
                let window=NSWindow(contentRect:rect,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
                window.contentView=hosting;window.setContentSize(rect.size)
                window.orderBack(nil)
                try await Task.sleep(for:.milliseconds(650))
                hosting.layoutSubtreeIfNeeded()
                let rep=hosting.bitmapImageRepForCachingDisplay(in:hosting.bounds)!
                hosting.cacheDisplay(in:hosting.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name+".png"))
                window.orderOut(nil)
            }
            try await capture("native-start")
            store.section = .models;try await capture("native-models")
            store.section = .extract
            try store.enqueue(input,"示例文档.pdf")
            guard let queuedDocument=store.pendingInputs.first else {throw Issue("多页文件未等待确认")}
            try require(queuedDocument.fullRange=="1-2" && store.taskCount==0,"两页默认全选且确认前不识别")
            store.decide(queuedDocument,pages:[1,2])
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.jobs.first?.file.pages.count==2,"工作台队列")
            try await capture("native-result")
            store.retry(store.jobs[0],using:.small,region:CGRect(x:0,y:0,width:1,height:0.2))
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            print("选区", store.proposal?.updated.text ?? store.notice)
            try require(store.proposal?.updated.text.contains("识别测试")==true,"框选 OCR 与对照")
            if let change=store.proposal {store.apply(change)}
            try require(store.jobs[0].dirty,"追加校对")
            store.section = .settings
            try await capture("native-settings")
            store.section = .queue
            try await capture("native-queue")
            // A private pasteboard leaves the user's clipboard untouched.
            let board=NSPasteboard.withUniqueName()
            defer {board.releaseGlobally()}
            let imageURL=root.appendingPathComponent("test.png")
            board.setData(try Data(contentsOf:imageURL),forType:.png)
            store.paste(board)
            let provider=NSItemProvider(item:imageURL.dataRepresentation as NSData,typeIdentifier:"public.file-url")
            try require(store.drop([provider]),"拖放输入")
            for _ in 0..<150 {
                if store.jobs.count>=3 {break}
                try await Task.sleep(for:.milliseconds(100))
            }
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.jobs.count==3 && store.jobs.dropFirst().allSatisfy{$0.file.text.contains("本地文档识别测试")},"截图粘贴和批量拖入")
            try store.enqueue(input,"取消任务.pdf")
            guard let cancelledDocument=store.pendingInputs.first else {throw Issue("多页文件未等待确认")}
            try require(cancelledDocument.fullRange=="1-2" && store.taskCount==0,"两页默认全选且确认前不识别")
            store.decide(cancelledDocument,pages:[1,2])
            store.cancel(store.jobs.last!.id)
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.jobs.last?.status=="已取消","取消排队任务")
            let crashed=try Worker("small",Pack.small.location)
            crashed.stop()
            try await Task.sleep(for:.milliseconds(300))
            do {
                _=try crashed.read(input.render(1))
                throw Issue("未检查到异常退出")
            } catch {try require(!error.localizedDescription.contains("未检查到"),"辅助进程退出可检测")}
            try store.enqueue(input,"再次识别.pdf")
            guard let retriedDocument=store.pendingInputs.first else {throw Issue("多页文件未等待确认")}
            try require(retriedDocument.fullRange=="1-2" && store.taskCount==0,"两页默认全选且确认前不识别")
            store.decide(retriedDocument,pages:[1,2])
            while store.taskCount>0 {try await Task.sleep(for:.milliseconds(100))}
            try require(store.jobs.last?.file.text.contains("1,280.50")==true,"重建进程与恢复识别")
        }
        print("ALL PASSED")
    }
}

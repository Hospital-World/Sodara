import SwiftUI

struct Review:View {
    @EnvironmentObject var store:Workspace
    @Binding var job:Job
    @State private var zoom:CGFloat=1
    @State private var focused:UUID?
    @State private var region:CGRect?
    @State private var drawing=false
    @State private var image:CGImage?
    @State private var search=""
    @State private var replacement=""
    @State private var find=false
    @State private var showPages=false
    private var tab:Int {job.reviewTab}
    @State private var previewError=""
    @State private var undoBlocks:[Segment]?
    private var busy:Bool {store.busy(job.id)}
    var body:some View {
        VStack(spacing:0) {
            if busy && job.sheet != nil {
                HStack(spacing:18) {
                    progress(.toolbar).frame(maxWidth:.infinity,alignment:.leading)
                    cancelButton
                }.padding(.horizontal,18).frame(height:52)
                Divider()
            } else if !busy && (!job.failures.isEmpty || job.status=="已取消") {
                HStack(spacing:10) {
                    Text(job.status=="已取消" ? "已取消":"\(job.failures.count) 页待重试")
                    Spacer()
                    if !job.failures.isEmpty && job.source.count>0 {
                        Button("重试失败页"){store.retry(job,using:store.pack,failed:true)}
                    }
                }.foregroundStyle(Palette.quiet).padding(.horizontal,18).frame(height:38)
                Divider()
            }
            if let page=job.sheet {
                HSplitView {
                    VStack(spacing:0) {
                        previewTools
                        Divider()
                        if job.source.count==0 {
                            VStack(spacing:12){
                                Text("校对文件没有附带原件").foregroundStyle(Palette.quiet)
                                Button("关联原件…"){ if let i=store.current {store.associate(i);load()} }
                            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                        } else if let blocks=job.source.body(page.number) {
                            wordOriginal(blocks,page)
                        } else if let image {
                            Original(image:image,blocks:page.blocks.map{$0.rotated(by:job.angle(for:page)-page.rotation)},zoom:zoom,drawing:drawing,showBounds:tab==2,focused:$focused,region:$region)
                        } else if !previewError.isEmpty {Text(previewError).padding().frame(maxWidth:.infinity,maxHeight:.infinity)}
                        else {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
                        Divider()
                        pageTools
                    }.frame(minWidth:305,idealWidth:490,maxWidth:.infinity)
                    VStack(spacing:0) {
                        editorTools
                        Divider()
                        if find && tab==0 {searchBar;Divider()}
                        if let message=page.error {
                            ContentUnavailableView("本页未完成",systemImage:"doc.badge.ellipsis",description:Text(message))
                        } else if tab==0 { editor(page) }
                        else if tab==2 {jsonView(page)}
                        else {
                            ScrollView {
                                Text(ResultFile(name:job.file.name,pages:[page]).markdown).font(.system(.body,design:.monospaced))
                                    .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(18)
                            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                        }
                        Divider()
                        HStack {
                            Text(page.displayMethod).lineLimit(1).help(page.displayMethod + (page.rotation == 0 ? "":" · 识别方向顺时针旋转 \(page.rotation)°"))
                            Spacer()
                            ElapsedLabel(timing:job.timing,compact:true)
                            Text("\(page.text.count) 字")
                            Menu("复制") {
                                Button("复制本页"){store.copy(page.text)}
                                Button("复制全文"){store.copy(job.file.text)}
                                Button("复制 Markdown"){store.copy(job.file.markdown)}
                                Button("复制本页 JSON"){if let text=try? PageJSON(name:job.file.name,page:page).string {store.copy(text)}}
                            }.fixedSize()
                            Button {store.requestExport([job])} label:{
                                Label("导出…",systemImage:"square.and.arrow.up")
                            }.buttonStyle(PrimaryAction()).fixedSize().help("选择 JSON、Word、PDF 等导出格式  ⌘E")
                        }.font(.caption).foregroundStyle(Palette.quiet).padding(.horizontal,12).frame(height:45)
                    }.frame(minWidth:345,maxWidth:.infinity).background(Palette.paper)
                }
            } else if busy {
                VStack(spacing:22) {
                    if store.running.contains(job.id) {ScanningDocument()}
                    else {Image(systemName:"doc.on.doc").font(.system(size:38,weight:.light)).foregroundStyle(Palette.quiet)}
                    Text(job.shortTitle).font(.system(size:17,weight:.medium))
                        .lineLimit(1).truncationMode(.middle)
                    progress(.firstPage)
                    cancelButton
                }.frame(width:324).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ContentUnavailableView(job.status,systemImage:"doc",description:Text(job.importError ?? "可重新打开文档。"))
            }
        }
        .background(Palette.paper)
        .onChange(of:tab,initial:true) {_,value in
            if value==2 {
                drawing=false;region=nil
                if focused==nil {focused=job.sheet?.blocks.first?.id}
            }
        }
        .onChange(of:job.sheet?.id,initial:true){_,_ in reset()}
        .onChange(of:job.sheet?.blocks.first?.id){_,_ in reset()}
        .onChange(of:job.sheet?.rotation){_,_ in reset()}
        .onChange(of:job.source.count){_,_ in load()}
    }
    private var cancelButton:some View {
        Button("取消"){store.cancel(job.id)}.buttonStyle(SecondaryAction())
    }
    private func progress(_ layout:ExtractionProgress.Layout)->some View {
        ExtractionProgress(layout:layout,status:job.progressStatus,processed:job.processed,total:job.total,running:store.running.contains(job.id))
    }
    private var previewTools:some View {
        HStack(spacing:10) {
            if let folder=job.folder {
                Button {store.showQueue(folder)} label:{Image(systemName:"chevron.left")}
                    .help("返回「\(folder.name)」").accessibilityLabel("返回文件夹")
            }
            Button {showPages=true} label:{Image(systemName:"sidebar.left")}.help("缩略图与页码")
                .popover(isPresented:$showPages) {
                    ScrollView {
                        LazyVStack(spacing:6){
                            ForEach(job.file.pages.indices,id:\.self){k in
                                Button {
                                    job.page=k;showPages=false
                                } label:{
                                    HStack {
                                        Thumb(source:job.source,number:job.file.pages[k].number,rotation:job.angle(for:job.file.pages[k]))
                                        Text("第 \(job.file.pages[k].number) 页")
                                        Spacer()
                                        if k==job.page {Image(systemName:"checkmark")}
                                    }.padding(5).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.padding(10)
                    }.frame(width:185,height:330)
                }
            Button {zoom=max(0.6,zoom-0.2)} label:{Image(systemName:"minus.magnifyingglass")}
            Button("\(Int((zoom*100).rounded()))%"){zoom=1}.monospacedDigit()
            Button {zoom=min(5,zoom+0.2)} label:{Image(systemName:"plus.magnifyingglass")}
            Spacer()
            Button {
                job.rotatePreview()
                if let r=region {region=CGRect(x:1-r.maxY,y:r.minX,width:r.height,height:r.width)}
                load()
            } label:{Image(systemName:"rotate.right")}
                .disabled(busy || image==nil).help("顺时针旋转预览 90°，保留识别结果")
            Button {drawing.toggle();region=nil} label:{
                Label(drawing ? "取消框选":"框选",systemImage:"viewfinder")
            }.disabled(image==nil)
        }.buttonStyle(.borderless).padding(.horizontal,12).frame(height:45)
    }
    private var pageTools:some View {
        HStack(spacing:8) {
            Button {job.page-=1} label:{Image(systemName:"chevron.left")}.disabled(job.page<=0)
            Text("\(job.sheet?.number ?? 0) / \(max(job.source.count,job.file.pages.last?.number ?? 0))").monospacedDigit()
            Button {job.page+=1} label:{Image(systemName:"chevron.right")}.disabled(job.page+1>=job.file.pages.count)
            Spacer()
            if job.source.count>0,job.source.body(job.sheet?.number ?? 0)==nil {
                Menu(region==nil ? "重新提取":"提取选区") {
                    Button("标准 OCR"){store.retry(job,using:store.model,region:region)}
                    Button("增强提取"){store.retry(job,using:.enhanced,region:region,mode:region==nil ? "page":"text")}
                    if region != nil {
                        Button("增强 · 表格"){store.retry(job,using:.enhanced,region:region,mode:"table")}
                        Button("增强 · 公式"){store.retry(job,using:.enhanced,region:region,mode:"formula")}
                    }
                }.fixedSize().disabled(busy)
            }
        }.padding(.horizontal,12).frame(height:45)
    }
    private var editorTools:some View {
        HStack {
            Picker("",selection:$job.reviewTab){
                Text("校对").tag(0);Text("Markdown").tag(1);Text("JSON").tag(2)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer()
            Button {find.toggle();job.reviewTab=0} label:{Image(systemName:"magnifyingglass")}.keyboardShortcut("f").buttonStyle(.plain)
        }.padding(.horizontal,12).frame(height:45)
    }
    private var searchBar:some View {
        HStack {
            TextField("查找本页",text:$search)
            TextField("替换为",text:$replacement)
            Button("替换全部"){
                guard let page=job.sheet else {return}
                undoBlocks=page.blocks
                for i in page.blocks.indices {
                    let s=page.blocks[i].text
                    if s.contains(search) {job.file.pages[job.page].blocks[i].edit(s.replacingOccurrences(of:search,with:replacement))}
                }
                job.dirty=true
            }.disabled(search.isEmpty)
            Button {if let saved=undoBlocks,let current=job.sheet {job.file.pages[job.page].blocks=saved;undoBlocks=current.blocks;job.dirty=true}}
                label:{Image(systemName:"arrow.uturn.backward")}.disabled(undoBlocks==nil).help("撤销或重做替换")
        }.padding(8)
    }
    private func editor(_ page:Sheet)->some View {
        ScrollViewReader {proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:4) {
                    ForEach(page.blocks) { block in
                        let marked=store.emphasize && (block.confidence ?? 1)<0.85
                        let matched=find && !search.isEmpty && block.text.contains(search)
                        HStack(alignment:.top,spacing:6) {
                            if marked {
                                Image(systemName:"exclamationmark.circle.fill").foregroundStyle(.orange)
                                    .help("置信度 \(Int((block.confidence ?? 0)*100))%，请核对原文")
                            }
                            TextField("空段落",text:binding(block.id),axis:.vertical)
                                .textFieldStyle(.plain).font(.system(size:15)).lineSpacing(5).lineLimit(1...)
                                .onTapGesture {focused=block.id}
                        }.padding(8).background(background(block.id,matched,marked),in:RoundedRectangle(cornerRadius:6))
                         .contentShape(Rectangle()).onTapGesture{focused=block.id}.id(block.id)
                    }
                }.padding(12)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .onChange(of:focused,initial:true){_,id in if let id {proxy.scrollTo(id,anchor:.center)}}
                .onChange(of:search){_,s in if let b=page.blocks.first(where:{$0.text.contains(s)}){proxy.scrollTo(b.id,anchor:.center)}}
        }
    }
    func binding(_ id:UUID)->Binding<String> {
        Binding(get:{job.sheet?.blocks.first(where:{$0.id==id})?.text ?? ""},set:{value in
            guard let i=job.sheet?.blocks.firstIndex(where:{$0.id==id}), job.sheet?.blocks[i].text != value else {return}
            job.file.pages[job.page].blocks[i].edit(value);job.dirty=true;focused=id
        })
    }
    func background(_ id:UUID,_ matched:Bool,_ marked:Bool)->Color {
        if matched {return .yellow.opacity(0.27)}
        if focused==id {return Palette.highlightFill}
        return marked ? .orange.opacity(0.09):.clear
    }
    private func wordOriginal(_ blocks:[Segment],_ page:Sheet)->some View {
        ScrollViewReader {proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    ForEach(Array(zip(blocks,page.blocks)),id:\.1.id){ item in
                        let id=item.1.id
                        Text(item.0.text).frame(maxWidth:.infinity,alignment:.leading).padding(8)
                            .background(focused==id ? Palette.highlightFill:.clear,in:RoundedRectangle(cornerRadius:6))
                            .contentShape(Rectangle()).onTapGesture{focused=id}.id(id).textSelection(.enabled)
                    }
                }.padding(12)
            }.onChange(of:focused){_,id in if let id {proxy.scrollTo(id,anchor:.center)}}
        }
    }
    private func jsonView(_ page:Sheet)->some View {
        let index=page.blocks.firstIndex{$0.id==focused} ?? 0
        let json=try? PageJSON(name:job.file.name,page:page)
        return VStack(spacing:0) {
            HStack(spacing:7) {
                Image(systemName:"scope").foregroundStyle(Palette.ink)
                Text(hint(page,index)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:2)
                Button {focused=page.blocks[index-1].id} label:{Image(systemName:"chevron.up")}.disabled(index==0).help("上一个文字块")
                Text("\(page.blocks.isEmpty ? 0:index+1) / \(page.blocks.count)").monospacedDigit()
                Button {focused=page.blocks[index+1].id} label:{Image(systemName:"chevron.down")}.disabled(index+1>=page.blocks.count).help("下一个文字块")
            }.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(Palette.ink)
                .padding(.horizontal,13).frame(height:36).background(Palette.sidebar)
            JSONInspector(json:json,focused:$focused).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
    private func hint(_ page:Sheet,_ index:Int)->String {
        if job.source.count==0 {return "关联原件后可定位"}
        if job.source.body(page.number) != nil {return "点击 JSON 定位原文段落"}
        if !page.blocks.isEmpty && page.blocks[index].bounds==nil {return "此块无坐标，可尝试「按图片重新识别」"}
        return "点击 JSON 或原图框互相定位"
    }
    func reset() {
        drawing=false;region=nil;focused=tab==2 ? job.sheet?.blocks.first?.id:nil;zoom=1;undoBlocks=nil;load()
    }
    func load() {
        image=nil;previewError=""
        guard let page=job.sheet,job.source.count>0,job.source.body(page.number)==nil else {return}
        do {image=try job.source.render(page.number,limit:1700,rotation:job.angle(for:page))}
        catch {previewError=error.localizedDescription}
    }
}

private struct Thumb:View {
    let source:Input,number:Int,rotation:Int
    @State private var thumb:CGImage?
    var body:some View {
        Group {
            if let thumb {Image(decorative:thumb,scale:1).resizable().scaledToFit()}
            else {Image(systemName:"doc.text")}
        }.frame(width:50,height:62).task {
            if source.body(number)==nil {thumb=try? source.render(number,limit:120,rotation:rotation)}
        }.onDisappear {thumb=nil}
    }
}

struct Original:View {
    let image:CGImage,blocks:[Segment],zoom:CGFloat,drawing:Bool,showBounds:Bool
    @Binding var focused:UUID?
    @Binding var region:CGRect?
    var body:some View {
        GeometryReader {box in
            let factor=min(max(1,box.size.width-28)/CGFloat(image.width),max(1,box.size.height-28)/CGFloat(image.height))*zoom
            let size=CGSize(width:CGFloat(image.width)*factor,height:CGFloat(image.height)*factor)
            ScrollViewReader {proxy in
                ScrollView([.horizontal,.vertical]) {
                    ZStack(alignment:.topLeading) {
                        Color.white
                        Image(decorative:image,scale:1).resizable().interpolation(.high).frame(width:size.width,height:size.height)
                        ForEach(blocks) {b in
                            if let r=b.bounds {
                                RoundedRectangle(cornerRadius:2).fill(b.id==focused ? Palette.highlight.opacity(0.20):Color.clear)
                                    .overlay(RoundedRectangle(cornerRadius:2).stroke(b.id==focused ? Palette.highlight:Palette.syntax.opacity(showBounds ? 0.52:0),lineWidth:b.id==focused ? 2:1))
                                    .frame(width:r.width*size.width,height:r.height*size.height)
                                    .contentShape(Rectangle()).onTapGesture{focused=b.id}
                                    .offset(x:r.minX*size.width,y:r.minY*size.height).id(b.id)
                            }
                        }
                        if drawing {
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance:2).onChanged {v in
                                    let rect=CGRect(x:min(v.startLocation.x,v.location.x)/size.width,y:min(v.startLocation.y,v.location.y)/size.height,
                                        width:abs(v.translation.width)/size.width,height:abs(v.translation.height)/size.height)
                                    let clipped=rect.intersection(CGRect(x:0,y:0,width:1,height:1))
                                    region=clipped.isEmpty ? nil:clipped
                                })
                        }
                        if let r=region {
                            Rectangle().fill(Palette.highlight.opacity(0.15)).overlay(Rectangle().stroke(Palette.highlight,lineWidth:2))
                                .frame(width:r.width*size.width,height:r.height*size.height).offset(x:r.minX*size.width,y:r.minY*size.height)
                                .allowsHitTesting(false)
                        }
                    }.frame(width:size.width,height:size.height).clipped().shadow(color:.black.opacity(0.12),radius:3)
                     .padding(14).frame(minWidth:box.size.width,minHeight:box.size.height)
                }.onChange(of:focused){_,id in if let id,zoom>1 {proxy.scrollTo(id,anchor:.center)}}
            }
        }.background(Palette.backdrop)
    }
}
struct Comparison:View {
    @EnvironmentObject var store:Workspace
    let change:Proposal
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("第 \(change.previous.number) 页 · 对比提取结果").font(.title2.bold())
            HStack {
                column("当前内容",change.previous.text)
                column(change.updated.method,change.updated.text)
            }
            HStack {
                Text(change.insert ? "选区内容将追加到本页末尾。":"替换将覆盖本页当前编辑。").foregroundStyle(Palette.quiet)
                Spacer()
                Button("保留原文"){store.proposal=nil}.keyboardShortcut(.cancelAction)
                Button(change.insert ? "追加选区":"替换本页"){store.apply(change)}.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width:780,height:500)
    }
    func column(_ title:String,_ text:String)->some View{
        VStack(alignment:.leading) {
            Text(title).font(.headline)
            ScrollView {Text(text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)}
                .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
        }
    }
}

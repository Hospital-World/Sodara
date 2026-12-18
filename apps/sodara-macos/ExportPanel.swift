import SwiftUI

extension Format {
    var info:(String,String,String) {
        switch self {
        case .json:return ("结构化 JSON","可重新校对，保留文字、坐标及来源","curlybraces")
        case .jsonl:return ("JSON Lines · JSONL","每页一行，适合批量处理","list.bullet.rectangle")
        case .txt:return ("纯文本 · TXT","按阅读顺序保留校对文字","text.alignleft")
        case .md:return ("Markdown · MD","保留标题、表格与公式","textformat")
        case .docx:return ("Word · DOCX","可编辑的段落和表格","doc.richtext")
        case .pdf:return ("文字版 PDF","重新分页，可搜索和复制","doc.text")
        case .html:return ("网页 · HTML","在浏览器中离线阅读","globe")
        case .xlsx:return ("Excel · XLSX","全文清单和独立表格工作表","tablecells")
        case .csv:return ("表格 · CSV","仅导出结构化表格，每表一份","tablecells.badge.ellipsis")
        case .tsv:return ("文本块 · TSV","逐块导出文字、位置及置信度","rectangle.split.3x1")
        }
    }
}

struct ExportPlan:Identifiable {
    let id=UUID()
    let jobs:[UUID]
    let title:String
    let suggested:Format
    let bulk:Bool
    private(set) var formats:[Format]
    mutating func select(_ format:Format) {
        guard format != .csv || tables>0 else {return}
        if !bulk {formats=[format]}
        else if let i=formats.firstIndex(of:format) {formats.remove(at:i)}
        else {formats.append(format)}
    }
    let tables:Int
    let pages:Int
    let preserveFolders:Bool
    init(_ batch:[Job],preferred:Format,bulk:Bool=false) {
        self.bulk=bulk
        preserveFolders=bulk && batch.contains{$0.folder != nil}
        jobs=batch.map(\.id)
        title=batch.count==1 ? batch[0].file.name:"\(batch.count) 份文档"
        pages=batch.reduce(0){$0+$1.file.pages.count}
        tables=batch.reduce(0){$0+$1.file.tables.count}
        let tab = !bulk && batch.count==1 ? batch[0].reviewTab:0
        suggested=tab==2 ? .json : tab==1 ? .md : (preferred == .csv && tables==0 ? .txt:preferred)
        formats=[suggested]
    }
}

extension Workspace {
    func requestExport(_ batch:[Job],bulk:Bool=false) {
        let valid=batch.filter{!$0.file.pages.isEmpty}
        guard !valid.isEmpty else {notify("还没有可导出的页面。");return}
        exportPlan=ExportPlan(valid,preferred:format,bulk:bulk)
    }
    func finishExport() {
        guard let plan=pendingExport else {return}
        pendingExport=nil
        let batch=jobs.filter{plan.jobs.contains($0.id)}
        export(batch,plan.formats,preserveFolders:plan.preserveFolders)
    }
}

struct ExportPanel:View {
    @EnvironmentObject var store:Workspace
    @State private var plan:ExportPlan
    init(plan:ExportPlan) {
        _plan=State(initialValue:plan)
    }
    private var buttonTitle:String {
        if plan.formats.isEmpty {return "导出"}
        if plan.formats.count==1 {return "导出 \(plan.formats[0].label)…"}
        return "导出 \(plan.formats.count) 种格式…"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text(plan.bulk ? "批量导出":"导出识别结果").font(.system(size:21,weight:.semibold))
                if plan.bulk {Text("格式可多选").font(.callout).foregroundStyle(Palette.quiet)}
                Spacer()
                Text("\(plan.pages) 页 · \(plan.tables) 个表格").foregroundStyle(Palette.quiet)
            }
            HStack {
                Text(plan.title).lineLimit(1).truncationMode(.middle)
                Spacer()
                if plan.preserveFolders {
                    Label("保留原目录和文件名",systemImage:"folder")
                        .help("在所选位置重建文件夹，重名时自动编号，已有文件不会被覆盖。")
                }
            }.foregroundStyle(Palette.quiet)
            group("结构化数据", [.json,.jsonl,.tsv,.csv])
            group("文档与表格", [.docx,.pdf,.xlsx,.md,.txt,.html])
            HStack {
                Text(note).font(.callout).foregroundStyle(Palette.quiet).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("取消"){store.exportPlan=nil}.keyboardShortcut(.cancelAction)
                Button(buttonTitle){
                    store.pendingExport=plan
                    store.exportPlan=nil
                }.buttonStyle(PrimaryAction()).keyboardShortcut(.defaultAction).disabled(plan.formats.isEmpty)
            }.frame(minHeight:38)
        }.padding(24).frame(width:646).background(Palette.surface).foregroundStyle(Palette.ink)
    }
    private var note:String {
        guard let format=plan.formats.first else {return "请至少选择一种导出格式。"}
        if plan.formats.count>1 {
            if plan.formats.contains(.csv) {return "仅有结构化表格的文档会生成 CSV，其他格式照常导出。"}
            return "选择一次保存位置，各格式文件放在一起。"
        }
        switch format {
        case .json,.jsonl: return "包含校对前原文与编辑结果，不嵌入原图。"
        case .csv: return "跳过没有结构化表格的文档。"
        case .tsv: return "每行一个文字块，坐标以左上角为原点。"
        default: return "使用当前校对内容，导出所有已提取页面。"
        }
    }
    private func group(_ title:String,_ formats:[Format])->some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(Palette.quiet)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                ForEach(formats,id:\.self){ f in
                    let selected=plan.formats.contains(f)
                    let disabled=f == .csv && plan.tables==0
                    Button{plan.select(f)} label:{
                        HStack(spacing:10) {
                            Image(systemName:f.info.2).font(.system(size:17)).frame(width:22).foregroundStyle(selected ? Palette.accent:Palette.quiet)
                            VStack(alignment:.leading,spacing:4) {
                                Text(f.info.0).font(.system(size:13,weight:.semibold))
                                Text(disabled ? "当前没有表格，请用 TSV 导出文本块":f.info.1)
                                    .font(.system(size:11)).foregroundStyle(Palette.quiet).lineLimit(1).minimumScaleFactor(0.85)
                            }
                            Spacer(minLength:1)
                            if plan.bulk {
                                Image(systemName:selected ? "checkmark.square.fill":"square")
                                    .foregroundStyle(selected ? Palette.accent:Palette.quiet)
                            } else if selected {Image(systemName:"checkmark.circle.fill").foregroundStyle(Palette.accent)}
                        }.padding(.horizontal,12).frame(height:57)
                            .background(selected ? Palette.wash:Palette.paper,in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(selected ? Palette.accent:Palette.edge,lineWidth:selected ? 1.5:1))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[]).disabled(disabled).opacity(disabled ? 0.6:1)
                }
            }
        }
    }
}

enum BatchWriter {
    // Allocate a fresh root per import, even for two sessions with the same name.
    private static func newRoot(_ name:String,in directory:URL) throws -> URL {
        var number=1
        while true {
            let label=number==1 ? name : name+" (\(number))"
            let url=directory.appendingPathComponent(label,isDirectory:true)
            do {
                try FileManager.default.createDirectory(at:url,withIntermediateDirectories:false)
                return url
            } catch CocoaError.fileWriteFileExists {number+=1}
        }
    }

    static func write(_ batch:[Job],_ formats:[Format],into destination:URL,preserveFolders:Bool) throws -> Int {
        guard !formats.isEmpty else {throw Issue("请至少选择一种导出格式。")}
        var roots=[UUID:URL]()
        var outputs=[(file:ResultFile,directory:URL,stem:String?)]()
        // Reserve directories before writing files, in case a subfolder has an output filename.
        for job in batch where !job.file.pages.isEmpty {
            if formats == [.csv] && job.file.tables.isEmpty {continue}
            guard preserveFolders,let folder=job.folder else {
                outputs.append((job.file,destination,nil))
                continue
            }
            let parts=(job.relativeName ?? "").components(separatedBy:"/")
            guard parts.count>=2,parts.first==folder.name,parts.last==job.file.name,
                  parts.allSatisfy({!$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0")}),
                  let dot=job.file.name.lastIndex(of:"."),dot != job.file.name.startIndex else {
                throw Issue("原文件路径无效：\(job.file.name)")
            }
            if roots[folder.id]==nil {roots[folder.id]=try newRoot(folder.name,in:destination)}
            guard var target=roots[folder.id] else {throw Issue("无法建立导出目录。")}
            for component in parts.dropFirst().dropLast() {
                target=target.appendingPathComponent(component,isDirectory:true)
                try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
            }
            outputs.append((job.file,target,String(job.file.name[..<dot])))
        }
        for item in outputs {
            for format in formats {
                if format == .csv && item.file.tables.isEmpty {continue}
                try autoreleasepool {
                    try item.file.write(format,into:item.directory,originalStem:item.stem)
                }
            }
        }
        return outputs.count
    }
}

import Foundation
import PDFKit

struct FolderSession:Identifiable,Equatable {
    let id=UUID()
    let name:String
}

struct ImportList {
    struct Entry {
        let url:URL
        let relativeName:String?
        var folder:FolderSession?
    }
    var entries=[Entry]()
    var issues=[String]()
    var folders=0
    var skipped=0

    static func scan(_ roots:[URL]) -> ImportList {
        var result=ImportList()
        let manager=FileManager.default
        let keys:Set<URLResourceKey>=[.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey,.isAliasFileKey]
        var seen=Set<String>()
        for root in roots {
            guard root.isFileURL else {result.issues.append("仅支持本地文件。");continue}
            do {
                let info=try root.resourceValues(forKeys:keys)
                guard info.isDirectory==true else {
                    if seen.insert(root.standardizedFileURL.path).inserted {
                        result.entries.append(Entry(url:root,relativeName:nil))
                    }
                    continue
                }
                result.folders+=1
                guard info.isSymbolicLink != true,info.isPackage != true else {
                    result.issues.append(root.lastPathComponent+" · 不扫描链接或软件包。");continue
                }
                guard let files=manager.enumerator(at:root,includingPropertiesForKeys:Array(keys),
                    options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{url,error in
                        result.issues.append(url.lastPathComponent+" · "+error.localizedDescription)
                        return true
                    }) else {result.issues.append(root.lastPathComponent+" · 无法读取文件夹。");continue}
                let folder=FolderSession(name:root.lastPathComponent)
                var batch=[Entry]()
                for case let url as URL in files {
                    do {
                        let attributes=try url.resourceValues(forKeys:keys)
                        if attributes.isSymbolicLink==true || attributes.isAliasFile==true {continue}
                        guard attributes.isRegularFile==true else {continue}
                        let ext=url.pathExtension.lowercased()
                        // JSON is a saved review session, never a source for batch OCR.
                        guard Input.supported.contains(ext),ext != "json",!url.lastPathComponent.hasPrefix("~$") else {
                            result.skipped+=1;continue
                        }
                        guard seen.insert(url.standardizedFileURL.path).inserted else {continue}
                        let name=url.pathComponents.suffix(url.pathComponents.count-root.pathComponents.count+1).joined(separator:"/")
                        batch.append(Entry(url:url,relativeName:name,folder:folder))
                    } catch {result.issues.append(url.lastPathComponent+" · "+error.localizedDescription)}
                }
                result.entries+=batch.sorted{($0.relativeName ?? "").localizedStandardCompare($1.relativeName ?? "") == .orderedAscending}
            } catch {result.issues.append(root.lastPathComponent+" · "+error.localizedDescription)}
        }
        return result
    }

    static func open(_ url:URL) throws -> Input {
        let ext=url.pathExtension.lowercased()
        let data=try Input.data(url)
        if ext=="pdf",PDFDocument(data:data)?.isLocked==true {throw Issue("PDF 已加密，请单独导入并输入密码。")}
        let input=try Input.open(data,ext:ext)
        guard input.count>0 else {throw Issue("文档没有可提取的内容。")}
        return input
    }
}

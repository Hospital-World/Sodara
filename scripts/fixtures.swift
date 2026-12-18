import AppKit
import PDFKit
let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let pdf=PDFDocument(url:base.appendingPathComponent("layer.pdf"))!
pdf.insert(PDFPage(image:NSImage(contentsOfFile:"test.png")!)!,at:1)
print(pdf.write(to:base.appendingPathComponent("mixed.pdf")))

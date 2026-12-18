import XCTest
@testable import Sodara

final class DocumentTests:XCTestCase {
    func testExport() throws {
        let table=Segment("<fcel>金额<nl><fcel>=1+1<nl>",kind:"table")
        let d=ResultFile(name:"测试.pdf",pages:[Sheet(number:1,blocks:[table])])
        XCTAssertTrue(d.markdown.contains("| 金额 |"))
        XCTAssertTrue(String(decoding:try d.payload(.csv)[0],as:UTF8.self).contains("'=1+1"))
        XCTAssertEqual(try ResultFile.load(d.payload(.json)[0]).text,d.text)
    }
    func testRange() async throws {
        try await MainActor.run {
            XCTAssertEqual(try Workspace.parsePages("2,1-3",3),[1,2,3])
            XCTAssertThrowsError(try Workspace.parsePages("1-4",3))
        }
    }
}

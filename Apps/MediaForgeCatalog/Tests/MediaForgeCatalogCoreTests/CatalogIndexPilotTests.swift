import MediaForgeCatalogCore
import Testing

@Suite("CatalogIndex pilot")
struct CatalogIndexPilotTests {
    @Test func aBlankQueryReturnsEveryPage() {
        #expect(CatalogIndex.pages(matching: "   ").count == CatalogIndex.pages.count)
    }

    @Test func aPageIsFoundByItsOwnTitle() throws {
        let page = try #require(CatalogIndex.page(.fileDrop))
        let hits = CatalogIndex.pages(matching: page.title)
        #expect(hits.contains { $0.id == .fileDrop })
    }

    @Test func nonsenseMatchesNothing() {
        #expect(CatalogIndex.pages(matching: "zzzz-not-a-page").isEmpty)
    }
}

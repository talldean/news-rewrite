import Foundation
import Testing
@testable import NewsRewrite

struct FeedParserTests {
    private func parse(_ xml: String) throws -> [FeedItem] {
        try FeedParser.parse(Data(xml.utf8))
    }

    private func rss(_ items: String) -> String {
        "<?xml version=\"1.0\"?><rss version=\"2.0\"><channel><title>Feed</title>\(items)</channel></rss>"
    }

    @Test func readsAnRSSItem() throws {
        let items = try parse(rss("""
            <item>
              <title>Council approves new bridge</title>
              <link>https://example.com/news/bridge</link>
              <guid isPermaLink="false">bridge-1</guid>
              <pubDate>Mon, 21 Dec 2026 10:30:00 GMT</pubDate>
              <description>&lt;p&gt;The council &lt;b&gt;voted&lt;/b&gt; 7-2.&lt;/p&gt;</description>
              <source url="https://publisher.example">The Example Times</source>
            </item>
            """))
        #expect(items.count == 1)
        let item = try #require(items.first)
        #expect(item.title == "Council approves new bridge")
        #expect(item.link == URL(string: "https://example.com/news/bridge"))
        #expect(item.guid == "bridge-1")
        #expect(item.date == Date(timeIntervalSince1970: 1_797_849_000))
        #expect(item.summary == "The council voted 7-2.")
        #expect(item.summaryHTML == "<p>The council <b>voted</b> 7-2.</p>")
        #expect(item.sourceName == "The Example Times")
        #expect(item.sourceURL == URL(string: "https://publisher.example"))
    }

    @Test func keepsItemsInFeedOrder() throws {
        let items = try parse(rss("""
            <item><title>First</title><link>https://example.com/1</link></item>
            <item><title>Second</title><link>https://example.com/2</link></item>
            <item><title>Third</title><link>https://example.com/3</link></item>
            """))
        #expect(items.map(\.title) == ["First", "Second", "Third"])
    }

    @Test func readsAnAtomEntry() throws {
        let items = try parse("""
            <?xml version="1.0"?>
            <feed xmlns="http://www.w3.org/2005/Atom">
              <title>Feed</title>
              <entry>
                <title>Rover finds ice</title>
                <link rel="self" href="https://example.com/api/entry/9"/>
                <link rel="alternate" href="https://example.com/science/ice"/>
                <id>tag:example.com,2026:9</id>
                <published>2026-12-21T10:30:00Z</published>
                <updated>2026-12-21T12:00:00Z</updated>
                <summary>Ice was found.</summary>
              </entry>
            </feed>
            """)
        let item = try #require(items.first)
        #expect(item.title == "Rover finds ice")
        // The "alternate" link is the article; "self" is the feed's own record.
        #expect(item.link == URL(string: "https://example.com/science/ice"))
        #expect(item.guid == "tag:example.com,2026:9")
        // The first date in the entry is kept.
        #expect(item.date == Date(timeIntervalSince1970: 1_797_849_000))
        #expect(item.summary == "Ice was found.")
    }

    @Test func usesAnAtomLinkWithNoRel() throws {
        let items = try parse("""
            <feed xmlns="http://www.w3.org/2005/Atom">
              <entry><title>Story</title><link href="https://example.com/story"/></entry>
            </feed>
            """)
        #expect(items.first?.link == URL(string: "https://example.com/story"))
    }

    @Test func readsCDATAAndEntities() throws {
        let items = try parse(rss("""
            <item>
              <title><![CDATA[Markets & money: <i>what</i> changed]]></title>
              <link>https://example.com/a</link>
            </item>
            <item>
              <title>AT&amp;T and &quot;the deal&quot;</title>
              <link>https://example.com/b</link>
            </item>
            """))
        #expect(items.map(\.title) == ["Markets & money: what changed", "AT&T and \"the deal\""])
    }

    @Test func dropsAnItemWithNoTitle() throws {
        let items = try parse(rss("""
            <item><link>https://example.com/untitled</link></item>
            <item><title>Kept</title><link>https://example.com/kept</link></item>
            """))
        #expect(items.map(\.title) == ["Kept"])
    }

    @Test func ignoresALinkThatIsNotAWebAddress() throws {
        let items = try parse(rss("<item><title>Story</title><link>javascript:alert(1)</link></item>"))
        #expect(items.count == 1)
        #expect(items.first?.link == nil)
    }

    @Test func leavesTheDateEmptyWhenItCannotBeRead() throws {
        let items = try parse(rss("""
            <item><title>Story</title><link>https://example.com/s</link><pubDate>sometime last week</pubDate></item>
            """))
        #expect(items.count == 1)
        #expect(items.first?.date == nil)
    }

    @Test func readsADateWithANumericZone() throws {
        let items = try parse(rss("""
            <item><title>Story</title><link>https://example.com/s</link><pubDate>Mon, 21 Dec 2026 05:30:00 -0500</pubDate></item>
            """))
        #expect(items.first?.date == Date(timeIntervalSince1970: 1_797_849_000))
    }

    @Test func throwsOnBrokenXML() {
        #expect(throws: (any Error).self) {
            try FeedParser.parse(Data("<rss><channel><item><title>Cut off".utf8))
        }
    }

    @Test func anEmptyFeedHasNoItems() throws {
        #expect(try parse(rss("")).isEmpty)
    }

    @Test func plainTextStripsTagsAndDecodesEntities() {
        #expect("<p>Tom &amp; Jerry</p>\n  <p>say&nbsp;&#39;hi&#39;</p>".plainText == "Tom & Jerry say 'hi'")
        #expect("  spaced   out  ".plainText == "spaced out")
        #expect("".plainText == "")
    }
}

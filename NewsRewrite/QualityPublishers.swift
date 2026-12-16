import Foundation

/// The publishers whose stories the app shows. Stories from anyone else are dropped.
///
/// This is an editorial choice, kept in one place so it is easy to review and
/// change. An entry matches the domain itself and any subdomain of it.
enum QualityPublishers {
    static let domains: Set<String> = [
        // Wire services and public broadcasters
        "reuters.com", "apnews.com", "bbc.com", "bbc.co.uk", "npr.org", "pbs.org",
        "cbc.ca", "abc.net.au", "dw.com", "france24.com", "aljazeera.com", "euronews.com",
        // Newspapers and news magazines
        "nytimes.com", "washingtonpost.com", "wsj.com", "theguardian.com", "ft.com",
        "economist.com", "latimes.com", "usatoday.com", "bostonglobe.com", "chicagotribune.com",
        "theatlantic.com", "newyorker.com", "time.com", "newsweek.com", "propublica.org",
        "telegraph.co.uk", "thetimes.com", "independent.co.uk", "theglobeandmail.com",
        // Broadcast and digital news
        "cnn.com", "nbcnews.com", "abcnews.go.com", "abcnews.com", "cbsnews.com",
        "politico.com", "axios.com", "thehill.com", "vox.com", "semafor.com",
        // Business
        "bloomberg.com", "cnbc.com", "fortune.com", "marketwatch.com", "barrons.com",
        // Technology and science
        "arstechnica.com", "theverge.com", "wired.com", "technologyreview.com",
        "nature.com", "science.org", "scientificamerican.com", "newscientist.com",
        "statnews.com", "nationalgeographic.com", "smithsonianmag.com",
        // Sports and entertainment
        "espn.com", "theathletic.com", "si.com", "variety.com", "hollywoodreporter.com",
    ]

    static func includes(host: String) -> Bool {
        let host = host.lowercased()
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

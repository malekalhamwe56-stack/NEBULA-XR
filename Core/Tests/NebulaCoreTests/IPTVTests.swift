import XCTest
@testable import NebulaCore

final class IPTVTests: XCTestCase {
    private let account = IPTVAccount.xtream(address: "http://tv.example:8080/player_api.php?x=1", user: "me", password: "a+b")!

    func testServerAddressIsCleaned() {
        guard case .xtream(let server, _, _) = account else { return XCTFail() }
        XCTAssertEqual(server.absoluteString, "http://tv.example:8080")
        XCTAssertEqual(account.api("get_series")?.absoluteString,
                       "http://tv.example:8080/player_api.php?username=me&password=a%2Bb&action=get_series")
        XCTAssertTrue(account.isUnencrypted)
    }

    func testPlaylistWithSignInBecomesAnAccount() {
        let found = IPTVAccount.playlist(address: "http://tv.example/get.php?username=u&password=p&type=m3u_plus")
        XCTAssertEqual(found, IPTVAccount.xtream(address: "http://tv.example", user: "u", password: "p"))
        XCTAssertNil(IPTVAccount.playlist(address: "file:///etc/hosts"))
    }

    func testSignIn() throws {
        let good = Data(#"{"user_info":{"auth":1,"status":"Active","exp_date":"1800000000"}}"#.utf8)
        XCTAssertEqual(try XtreamParser.signIn(good), Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertThrowsError(try XtreamParser.signIn(Data(#"{"user_info":{"auth":0}}"#.utf8)))
        XCTAssertThrowsError(try XtreamParser.signIn(Data(#"{"user_info":{"auth":1,"status":"Expired"}}"#.utf8)))
        XCTAssertThrowsError(try XtreamParser.signIn(Data("<html>".utf8)))
    }

    func testMixedNumbersAndText() throws {
        let data = Data(#"[{"stream_id":7,"name":"One","category_id":"3","stream_icon":""},{"stream_id":"8","name":"Two","category_id":4,"container_extension":"mkv","rating":7.5}]"#.utf8)
        let items = try XtreamParser.items(data, kind: .movie)
        XCTAssertEqual(items.map(\.id), ["7", "8"])
        XCTAssertEqual(items[1].category, "4")
        XCTAssertNil(items[0].poster)
        XCTAssertEqual(account.streams(for: items[1]).first?.absoluteString, "http://tv.example:8080/movie/me/a+b/8.m3u8")
    }

    func testSeriesEpisodesAreOrdered() throws {
        let data = Data(#"{"info":{"plot":"P"},"episodes":{"2":[{"id":"9","episode_num":1,"season":2,"title":"C"}],"1":[{"id":"6","episode_num":"2","season":1,"title":"B"},{"id":5,"episode_num":1,"season":1,"title":"A"}]}}"#.utf8)
        let detail = try XtreamParser.series(data)
        XCTAssertEqual(detail.episodes.map(\.title), ["A", "B", "C"])
        XCTAssertEqual(detail.seasons, [1, 2])
    }

    func testPlaylist() {
        let text = """
        #EXTM3U
        #EXTINF:-1 tvg-logo="http://i.example/a.png" group-title="News",Channel, One
        http://tv.example/live/1.ts
        #EXTINF:-1 group-title="Films",A Film
        http://tv.example/movie/2.mp4
        #EXTINF:-1 group-title="Shows",My Show S01 E02
        http://tv.example/series/3.mkv
        #EXTINF:-1 group-title="Shows",My Show S01E01
        http://tv.example/series/4.mkv
        """
        let catalogue = PlaylistCatalogue.parse(text)
        XCTAssertEqual(catalogue.items.map(\.kind), [.live, .movie, .series])
        XCTAssertEqual(catalogue.items[0].name, "Channel, One")
        XCTAssertEqual(catalogue.categories(.live).map(\.name), ["News"])
        XCTAssertEqual(catalogue.episodes[catalogue.items[2].id]?.count, 2)
        XCTAssertEqual(IPTVAccount.playlist(URL(string: "http://tv.example")!).streams(for: catalogue.items[0]).first?.pathExtension, "m3u8")
    }

    func testSavedItemsHoldNoAddress() throws {
        var item = MediaItem(id: "1", kind: .movie, name: "F", category: "", poster: nil)
        item.link = URL(string: "http://tv.example/movie/user/secret/1.mp4")
        var shelf = MediaShelf()
        shelf.toggleFavorite(item)
        let text = String(decoding: try JSONEncoder().encode(shelf), as: UTF8.self)
        XCTAssertFalse(text.contains("secret"))
    }

    func testProgress() {
        let film = MediaItem(id: "1", kind: .movie, name: "F", category: "", poster: nil)
        var shelf = MediaShelf()
        shelf.record(WatchEntry(item: film, episode: nil, position: 50, duration: 100))
        XCTAssertEqual(shelf.position(of: film, episode: nil), 50)
        shelf.record(WatchEntry(item: film, episode: nil, position: 99, duration: 100))
        XCTAssertTrue(shelf.watching.isEmpty)
    }
}

final class WebAppTests: XCTestCase {
    func testOwnAppGetsANameAndAStableColour() {
        let url = URL(string: "https://www.example.com/a")!
        let first = WebApp(name: " ", url: url), second = WebApp(name: "Mine", url: url)
        XCTAssertEqual(first.name, "example.com")
        XCTAssertEqual(second.name, "Mine")
        XCTAssertEqual(first.colour, second.colour)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertTrue(first.isOwn)
        XCTAssertFalse(WebApp.builtIn.contains { $0.isOwn })
        XCTAssertEqual(Set(WebApp.builtIn.map(\.id)).count, WebApp.builtIn.count)
    }
}

import XCTest
@testable import EilandCore

final class CallLinkTests: XCTestCase {
    func testTheRealSites() {
        let real: [(String, CallLink.Service)] = [
            ("https://zoom.us/j/123456789", .zoom), ("https://us02web.zoom.us/j/123456789?pwd=abc.1", .zoom), ("https://ZOOM.US/my/anna", .zoom),
            ("https://acme.zoomgov.com/j/16", .zoom), ("zoommtg://zoom.us/join?confno=123456789&pwd=1", .zoom), ("https://zoom.us:443/j/1", .zoom),
            ("https://meet.google.com/abc-defg-hij", .meet), ("https://meet.google.com/abc-defg-hij?authuser=1", .meet), ("https://meet.google.com/lookup/xyz12", .meet),
            ("https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%22Tid%22%3a%22x%22%7d", .teams),
            ("https://teams.microsoft.com/meet/2412345678?p=abc", .teams), ("https://teams.live.com/meet/9412345678", .teams), ("https://teams.cloud.microsoft/meet/1", .teams),
            ("msteams:/l/meetup-join/19%3ameeting_abc/0", .teams), ("msteams://teams.microsoft.com/l/meetup-join/19/0", .teams),
            ("https://acme.webex.com/acme/j.php?MTID=m1234", .webex), ("https://acme.webex.com/meet/anna", .webex),
            ("https://acme.webex.com/webappng/sites/acme/meeting/info/12", .webex),
            ("https://facetime.apple.com/join#v=1&p=abc&k=def", .faceTime), ("facetime://anna@example.com", .faceTime), ("facetime:+31612345678", .faceTime), ("facetime-audio://0612345678", .faceTime),
            ("https://whereby.com/anna", .whereby), ("https://acme.whereby.com/anna", .whereby),
            ("https://meet.jit.si/OurWeeklyTalk", .jitsi), ("jitsi-meet://meet.jit.si/OurWeeklyTalk", .jitsi),
            ("https://meet.around.co/r/design", .around),
        ]
        for (link, service) in real { XCTAssertEqual(CallLink(link)?.service, service, link) }
    }

    func testLookalikesNeverCount() {
        let false_ = [
            // Another site, however it is dressed up.
            "https://zoom.us.evil.com/j/123", "https://evilzoom.us/j/123", "https://zoom-us.com/j/123", "https://zoom.us.evil.com:443/j/1",
            "https://evil.com/zoom.us/j/123", "https://evil.com/?next=https://zoom.us/j/123", "https://evil.com/#https://zoom.us/j/123",
            "https://meet.google.com.evil.com/abc-defg-hij", "https://meet-google.com/abc-defg-hij", "https://notfacetime.apple.com/join",
            "https://teams.microsoft.com.evil.com/meet/1", "https://microsoft.com/l/meetup-join/1/0", "https://xmeet.jit.si/Room", "https://jit.si/Room",
            "https://whereby.com.evil.com/anna", "https://webex.com.evil.com/meet/anna", "https://facetime.apple.com.evil.com/join",
            // The part before the @ is only a name.
            "https://zoom.us@evil.com/j/123", "https://zoom.us:pass@evil.com/j/123", "https://evil.com@zoom.us/j/123", "https://evil.com\\@zoom.us/j/123",
            // Letters from another alphabet, and hidden ones.
            "https://z\u{043E}\u{043E}m.us/j/123", "https://zoom%2Eus.evil.com/j/123", "https://zoom.us\u{200B}.evil.com/j/123", "https://zoom.us%00.evil.com/j/123",
            // One step back, to a page of the same site that sends you on to any other.
            "https://meet.google.com/abc-defg-hij/../linkredirect?dest=https://evil.com/", "https://meet.google.com/abc-defg-hij/%2e%2e/linkredirect?dest=https://evil.com/",
            "https://meet.google.com/abc-defg-hij/%2E./linkredirect?dest=https://evil.com/", "https://zoom.us/j/1/../../signin", "https://zoom.us/j/./../signin",
            // Not safe, or not theirs.
            "http://zoom.us/j/123", "ftp://zoom.us/j/123", "javascript:alert(1)//zoom.us/j/1", "file:///Applications/zoom.us/j/1", "https://zoom.us:8443/j/123",
            "zoommtg://evil.com/join?confno=1", "zoommtg://zoom.us.evil.com/join", "zoommtg:join", "msteams://evil.com/l/meetup-join/1/0", "jitsi-meet://evil.com/Room",
            "facetime://evil.com/join", "facetime:", "facetime://", "notfacetime:anna@example.com",
            "https:zoom.us/j/1", "https:///zoom.us/j/1", "//zoom.us/j/1", "https://", "",
        ]
        for link in false_ {
            XCTAssertNil(CallLink(link), link)
            XCTAssertNil(CallLink.find(notes: "Join here: \(link) and bring coffee"), "in a text: " + link)
        }
    }

    func testOnlyTheRealLinkComesOutOfAScript() {
        let script = "javascript:alert('https://zoom.us/j/1')"
        XCTAssertNil(CallLink(script))
        XCTAssertEqual(CallLink.find(notes: script)?.url.absoluteString, "https://zoom.us/j/1", "what is between the quotes, and nothing of the script")
    }

    func testOtherPagesOfThoseSitesAreNoCall() {
        for link in ["https://zoom.us", "https://zoom.us/", "https://zoom.us/download", "https://us02web.zoom.us/u/kdfj38", "https://meet.google.com", "https://meet.google.com/landing",
                     "https://teams.microsoft.com/meetingOptions/?organizerId=1", "https://dialin.teams.microsoft.com/2151?id=1", "https://teams.microsoft.com/l/channel/19/General",
                     "https://help.webex.com/en-us", "https://acme.webex.com/acme/globalcallin.php?MTID=1", "https://whereby.com/information/tos", "https://whereby.com", "https://around.co/pricing"] {
            XCTAssertNil(CallLink(link), link)
        }
    }

    func testInARealInvitation() throws {
        let zoom = """
        Anna is inviting you to a scheduled Zoom meeting.

        Join Zoom Meeting
        https://us02web.zoom.us/j/81234567890?pwd=Zm9v.1

        Find your local number: https://us02web.zoom.us/u/kbXyz
        """
        XCTAssertEqual(CallLink.find(notes: zoom)?.url.absoluteString, "https://us02web.zoom.us/j/81234567890?pwd=Zm9v.1")
        let teams = "________________\nMicrosoft Teams meeting\nJoin: https://aka.ms/JoinTeamsMeeting?omkt=en-US\n" +
            "Click here to join the meeting<https://teams.microsoft.com/l/meetup-join/19%3ameeting_x%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d>\nMeeting options<https://teams.microsoft.com/meetingOptions/?a=1>"
        XCTAssertEqual(CallLink.find(notes: teams)?.url.absoluteString, "https://teams.microsoft.com/l/meetup-join/19%3ameeting_x%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d")
        let page = #"<p>Join <a href="https://acme.webex.com/acme/j.php?MTID=m1&amp;UID=2">here</a>.</p>"#
        XCTAssertEqual(CallLink.find(notes: page)?.url.absoluteString, "https://acme.webex.com/acme/j.php?MTID=m1&UID=2")
        XCTAssertEqual(CallLink.find(notes: "[Join](https://meet.google.com/abc-defg-hij).")?.url.absoluteString, "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(CallLink.find(notes: "See you (https://meet.jit.si/Coffee)!")?.url.absoluteString, "https://meet.jit.si/Coffee")
    }

    func testLinksThatOutlookAndGooglePutAround() {
        let outlook = "https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fteams.microsoft.com%2Fl%2Fmeetup-join%2F19%253ameeting%2F0%3Fcontext%3D1&data=05%7C01&reserved=0"
        XCTAssertEqual(CallLink.find(notes: outlook)?.url.absoluteString, "https://teams.microsoft.com/l/meetup-join/19%3ameeting/0?context=1")
        XCTAssertEqual(CallLink.find(notes: "https://www.google.com/url?q=https%3A%2F%2Fzoom.us%2Fj%2F1%3Fpwd%3D2&sa=D")?.url.absoluteString, "https://zoom.us/j/1?pwd=2")
        for wrong in ["https://www.google.com/url?q=https%3A%2F%2Fzoom.us.evil.com%2Fj%2F1", "https://safelinks.protection.outlook.com.evil.com/?url=https%3A%2F%2Fzoom.us%2Fj%2F1",
                      "https://www.google.com.evil.com/url?q=https%3A%2F%2Fzoom.us%2Fj%2F1", "https://www.google.com/url?q=http%3A%2F%2Fzoom.us%2Fj%2F1"] {
            XCTAssertNil(CallLink.find(notes: wrong), wrong)
        }
    }

    func testWithoutTheBeginningOfTheLink() {
        XCTAssertEqual(CallLink.find(place: "meet.google.com/abc-defg-hij")?.url.absoluteString, "https://meet.google.com/abc-defg-hij")
        XCTAssertEqual(CallLink.find(place: "Zoom: acme.zoom.us/my/anna.")?.url.absoluteString, "https://acme.zoom.us/my/anna")
        for wrong in ["evil.com/zoom.us/j/1", "evilzoom.us/j/1", "zoom.us.evil.com/j/1", "anna@zoom.us/j/1", "x-zoom.us/j/1", "zoom.us"] {
            XCTAssertNil(CallLink.find(place: wrong), wrong)
        }
    }

    func testTheLinkOfTheEventComesFirst() {
        let zoom = URL(string: "https://zoom.us/j/1")!, meet = "https://meet.google.com/abc-defg-hij", jitsi = "https://meet.jit.si/Coffee"
        XCTAssertEqual(CallLink.find(url: zoom, place: meet, notes: jitsi)?.service, .zoom)
        XCTAssertEqual(CallLink.find(place: meet, notes: jitsi)?.service, .meet)
        XCTAssertEqual(CallLink.find(url: URL(string: "https://www.google.com/calendar/event?eid=1"), place: "Room 4", notes: jitsi)?.service, .jitsi)
        XCTAssertNil(CallLink.find(url: URL(string: "https://example.com"), place: "Room 4", notes: "Bring cake"))
        XCTAssertNil(CallLink.find())
    }

    func testAVeryLongStoryTakesNoTime() {
        let start = Date()
        XCTAssertNil(CallLink.find(notes: String(repeating: "zoom.us zoom.us. https:// a.b.c.d.e-f ", count: 20_000)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testThePlaceIsNeverALink() {
        let zoom = CallLink("https://zoom.us/j/1")
        XCTAssertEqual(CallLink.place("Room 4.12", call: zoom), "Room 4.12")
        XCTAssertEqual(CallLink.place("Café Anna\nStreet 1\nAmsterdam", call: nil), "Café Anna")
        XCTAssertEqual(CallLink.place("Room 1; Microsoft Teams Meeting", call: nil), "Room 1")
        XCTAssertEqual(CallLink.place("https://zoom.us/j/1", call: zoom), "Zoom")
        XCTAssertEqual(CallLink.place("zoom.us/j/1", call: zoom), "Zoom")
        XCTAssertEqual(CallLink.place(nil, call: zoom), "Zoom")
        XCTAssertNil(CallLink.place(" \n ", call: nil))
        XCTAssertNil(CallLink.place("https://example.com/map", call: nil))
    }
}

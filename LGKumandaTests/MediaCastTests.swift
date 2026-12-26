import XCTest
@testable import LGKumanda

final class MediaCastTests: XCTestCase {
    func testLocationMustPointAtTheTV() {
        let reply = "HTTP/1.1 200 OK\r\nST: urn:schemas-upnp-org:service:AVTransport:1\r\nLOCATION: http://192.168.1.9:1086/\r\n\r\n"
        XCTAssertEqual(DLNA.location(from: reply, host: "192.168.1.9")?.absoluteString, "http://192.168.1.9:1086/")
        XCTAssertNil(DLNA.location(from: reply, host: "192.168.1.10"))
        XCTAssertNil(DLNA.location(from: "LOCATION: http://user:pw@192.168.1.9/\r\n", host: "192.168.1.9"))
        XCTAssertNil(DLNA.location(from: "LOCATION: https://192.168.1.9/\r\n", host: "192.168.1.9"))
    }

    func testControlURLIsTheAVTransportServiceOnTheSameHost() {
        let description = """
        <root xmlns="urn:schemas-upnp-org:device-1-0"><device><serviceList>
        <service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/rc</controlURL></service>
        <service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>upnp/control/AVTransport1</controlURL></service>
        </serviceList></device></root>
        """
        let location = URL(string: "http://192.168.1.9:1086/dmr/desc.xml")!
        XCTAssertEqual(DLNA.controlURL(description: Data(description.utf8), location: location)?.absoluteString,
                       "http://192.168.1.9:1086/dmr/upnp/control/AVTransport1")
        let based = description.replacingOccurrences(of: "<device>", with: "<URLBase>http://192.168.1.9:2000/</URLBase><device>")
        XCTAssertEqual(DLNA.controlURL(description: Data(based.utf8), location: location)?.absoluteString,
                       "http://192.168.1.9:2000/upnp/control/AVTransport1")
        let elsewhere = description.replacingOccurrences(of: "upnp/control/AVTransport1", with: "http://10.0.0.1/x")
        XCTAssertNil(DLNA.controlURL(description: Data(elsewhere.utf8), location: location))
        let none = description.replacingOccurrences(of: "AVTransport:1", with: "ConnectionManager:1")
        XCTAssertNil(DLNA.controlURL(description: Data(none.utf8), location: location))
    }

    func testMessagesEscapeEverything() {
        let url = URL(string: "http://192.168.1.4:5000/m/a.jpg?x=1&y=2")!
        let metadata = DLNA.metadata(url: url, title: "<Tatil & deniz>", mime: "image/jpeg", kind: .photo, size: 1234)
        XCTAssertTrue(metadata.contains("&lt;Tatil &amp; deniz&gt;"))
        XCTAssertTrue(metadata.contains("x=1&amp;y=2"))
        XCTAssertTrue(metadata.contains("object.item.imageItem.photo"))
        XCTAssertTrue(metadata.contains("size=\"1234\""))
        let envelope = DLNA.envelope(action: "SetAVTransportURI", arguments: [("CurrentURIMetaData", metadata)])
        XCTAssertFalse(envelope.contains("<DIDL-Lite"), "metadata must be escaped inside the envelope")
        XCTAssertTrue(envelope.contains("<InstanceID>0</InstanceID>"))
        // The envelope stays well-formed XML.
        XCTAssertTrue(XMLParser(data: Data(envelope.utf8)).parse())
    }

    func testWebVideosGoToTheTVWithTheirOwnAddress() async throws {
        let hls = try XCTUnwrap(WebVideo.parse(["url": "https://cdn.example.com/a/master.m3u8", "title": "Maç"]))
        XCTAssertEqual(MediaCast.webMIME(hls), "application/x-mpegURL")
        let mp4 = try XCTUnwrap(WebVideo.parse(["url": "https://cdn.example.com/v.mp4"]))
        XCTAssertEqual(MediaCast.webMIME(mp4), "video/mp4")
        XCTAssertEqual(CastSource.web(hls).kind, .video)
        XCTAssertEqual(CastSource.web(hls).title, "Maç")

        FakeRenderer.reset(failFirstSet: false)
        URLProtocol.registerClass(FakeRenderer.self)
        defer { URLProtocol.unregisterClass(FakeRenderer.self) }
        let renderer = DLNARenderer(control: URL(string: "http://192.168.1.9:1086/AVTransport/control")!)
        try await renderer.open(hls.url, title: hls.title, mime: MediaCast.webMIME(hls), kind: .video, size: nil)
        XCTAssertTrue(FakeRenderer.bodies[0].contains("<CurrentURI>https://cdn.example.com/a/master.m3u8</CurrentURI>"))
        XCTAssertTrue(FakeRenderer.bodies[0].contains("application/x-mpegURL"))
        XCTAssertFalse(FakeRenderer.bodies[0].contains("size="), "a web video's size is unknown")
    }

    func testTimesRoundTrip() {
        XCTAssertEqual(DLNA.seconds("1:02:03"), 3723)
        XCTAssertEqual(DLNA.seconds("0:00:05.500"), 5.5)
        XCTAssertNil(DLNA.seconds("NOT_IMPLEMENTED"))
        XCTAssertNil(DLNA.seconds(nil))
        XCTAssertEqual(DLNA.time(3723), "1:02:03")
        XCTAssertEqual(DLNA.time(-4), "0:00:00")
        XCTAssertEqual(DLNA.time(.nan), "0:00:00")
    }

    func testReplyValuesAreReadByLocalName() {
        let reply = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">
        <Track>1</Track><TrackDuration>0:01:30</TrackDuration><RelTime>0:00:12</RelTime></u:GetPositionInfoResponse></s:Body></s:Envelope>
        """
        let values = DLNA.values(Data(reply.utf8))
        XCTAssertEqual(values["TrackDuration"], "0:01:30")
        XCTAssertEqual(values["RelTime"], "0:00:12")
    }

    func testRequestsAndRanges() throws {
        let request = try XCTUnwrap(MediaRequest(head: "GET /m/abc.mp4?t=1 HTTP/1.1\r\nHost: x\r\nRange: bytes=100-\r\ngetcontentFeatures.dlna.org: 1"))
        XCTAssertEqual(request.path, "/m/abc.mp4")
        XCTAssertEqual(request.range, "bytes=100-")
        XCTAssertTrue(request.wantsFeatures)
        XCTAssertNil(MediaRequest(head: "POST /m/a HTTP/1.1"))

        XCTAssertEqual(MediaRequest.byteRange(nil, size: 1000), 0...999)
        XCTAssertEqual(MediaRequest.byteRange("bytes=100-", size: 1000), 100...999)
        XCTAssertEqual(MediaRequest.byteRange("bytes=100-199", size: 1000), 100...199)
        XCTAssertEqual(MediaRequest.byteRange("bytes=900-5000", size: 1000), 900...999)
        XCTAssertEqual(MediaRequest.byteRange("bytes=-100", size: 1000), 900...999)
        XCTAssertNil(MediaRequest.byteRange("bytes=1000-", size: 1000))
        XCTAssertNil(MediaRequest.byteRange("bytes=200-100", size: 1000))
        XCTAssertNil(MediaRequest.byteRange(nil, size: 0))

        let reply = MediaRequest.reply(for: request, size: 1000, mime: "video/mp4", kind: .video)
        XCTAssertEqual(reply.status, 206)
        XCTAssertTrue(reply.head.contains("Content-Range: bytes 100-999/1000"))
        XCTAssertTrue(reply.head.contains("Content-Length: 900"))
        XCTAssertTrue(reply.head.contains("transferMode.dlna.org: Streaming"))
        XCTAssertTrue(reply.head.contains("contentFeatures.dlna.org: DLNA.ORG_OP=01"))
        let bad = MediaRequest(head: "GET /m/a HTTP/1.1\r\nRange: bytes=5000-")!
        XCTAssertEqual(MediaRequest.reply(for: bad, size: 1000, mime: "video/mp4", kind: .video).status, 416)
    }

    func testServerGivesOnlyPublishedFilesWithRanges() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let server = MediaServer(wifiOnly: false)
        let port = try await server.start()
        defer { server.stop() }
        let path = server.publish(.init(file: file, mime: "image/jpeg", kind: .photo))
        let url = URL(string: "http://127.0.0.1:\(port)\(path)")!

        let (whole, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(whole, bytes)

        var ranged = URLRequest(url: url)
        ranged.setValue("bytes=1000-1999", forHTTPHeaderField: "Range")
        let (part, partResponse) = try await URLSession.shared.data(for: ranged)
        XCTAssertEqual((partResponse as? HTTPURLResponse)?.statusCode, 206)
        XCTAssertEqual(part, bytes[1000...1999])

        let (_, missing) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/m/other.jpg")!)
        XCTAssertEqual((missing as? HTTPURLResponse)?.statusCode, 404)
        server.withdraw(path)
        let (_, gone) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((gone as? HTTPURLResponse)?.statusCode, 404)
    }

    func testImagesBecomeUprightJPEGsNoLargerThan4K() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 5000, height: 2500)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 5000, height: 2500))
        }
        let jpeg = try XCTUnwrap(MediaCast.jpeg(try XCTUnwrap(image.pngData())))
        let written = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(written.size.width * written.scale, 3840)
        XCTAssertEqual(written.size.height * written.scale, 1920)
        XCTAssertNil(MediaCast.jpeg(Data("not an image".utf8)))
    }

    func testFilesAreServedInPlaceUnlessTheTVCannotOpenThem() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func picture(_ size: CGSize) -> UIImage {
            UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { c in
                UIColor.blue.setFill(); c.fill(CGRect(origin: .zero, size: size))
            }
        }
        let small = folder.appendingPathComponent("small.jpg")
        try XCTUnwrap(picture(CGSize(width: 800, height: 600)).jpegData(compressionQuality: 0.8)).write(to: small)
        let smallItem = try await MediaCast.servable(.file(small))
        XCTAssertEqual(smallItem.file, small, "a TV-ready JPEG is sent as it is")
        XCTAssertEqual(smallItem.mime, "image/jpeg")

        let large = folder.appendingPathComponent("large.png")
        try XCTUnwrap(picture(CGSize(width: 6000, height: 3000)).pngData()).write(to: large)
        let largeItem = try await MediaCast.servable(.file(large))
        XCTAssertNil(largeItem.file, "a picture larger than 4K is made smaller in memory")
        XCTAssertEqual(largeItem.mime, "image/jpeg")

        let movie = folder.appendingPathComponent("tatil.MOV")
        try Data([0, 0, 0, 20]).write(to: movie)
        let movieItem = try await MediaCast.servable(.file(movie))
        XCTAssertEqual(movieItem.file, movie)
        XCTAssertEqual(movieItem.kind, .video)
        XCTAssertEqual(movieItem.mime, "video/mp4")
        XCTAssertEqual(CastSource.file(movie).title, "tatil")

        let missing = folder.appendingPathComponent("yok.mp4")
        do { _ = try await MediaCast.servable(.file(missing)); XCTFail("a missing file must fail") } catch {}
    }

    func testServerGivesBytesMadeInMemory() async throws {
        let server = MediaServer(wifiOnly: false)
        let port = try await server.start()
        defer { server.stop() }
        let bytes = Data(repeating: 7, count: 5000)
        let path = server.publish(.init(data: bytes, mime: "image/jpeg", kind: .photo))
        XCTAssertTrue(path.hasSuffix(".jpg"))
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        request.setValue("bytes=10-19", forHTTPHeaderField: "Range")
        let (part, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 206)
        XCTAssertEqual(part.count, 10)
    }

    func testOpeningSendsTheAddressThenPlayAndRetriesAfterStop() async throws {
        FakeRenderer.reset(failFirstSet: true)
        URLProtocol.registerClass(FakeRenderer.self)
        defer { URLProtocol.unregisterClass(FakeRenderer.self) }
        let renderer = DLNARenderer(control: URL(string: "http://192.168.1.9:1086/AVTransport/control")!)
        let media = URL(string: "http://192.168.1.4:5000/m/x.mp4")!
        try await renderer.open(media, title: "Video", mime: "video/mp4", kind: .video, size: 10)
        XCTAssertEqual(FakeRenderer.actions, ["SetAVTransportURI", "Stop", "SetAVTransportURI", "Play"])
        XCTAssertTrue(FakeRenderer.bodies[0].contains("<CurrentURI>http://192.168.1.4:5000/m/x.mp4</CurrentURI>"))
        XCTAssertTrue(FakeRenderer.bodies[0].contains("object.item.videoItem"))
        let position = try await renderer.position()
        XCTAssertEqual(position, .init(position: 12, duration: 90))
        try await renderer.seek(to: 75)
        XCTAssertTrue(FakeRenderer.bodies.last!.contains("<Target>0:01:15</Target>"))
    }
}

/// Answers AVTransport calls like a TV; the first SetAVTransportURI can be refused.
final class FakeRenderer: URLProtocol {
    nonisolated(unsafe) static var actions: [String] = []
    nonisolated(unsafe) static var bodies: [String] = []
    nonisolated(unsafe) static var failFirstSet = false
    static func reset(failFirstSet: Bool) { actions = []; bodies = []; self.failFirstSet = failFirstSet }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "192.168.1.9" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let action = request.value(forHTTPHeaderField: "SOAPAction")?.components(separatedBy: "#").last?.replacingOccurrences(of: "\"", with: "") ?? ""
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; body.append(buffer, count: n) }
        }
        Self.actions.append(action)
        Self.bodies.append(String(decoding: body, as: UTF8.self))
        var status = 200
        var reply = "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><u:\(action)Response xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\">"
        if action == "GetPositionInfo" { reply += "<TrackDuration>0:01:30</TrackDuration><RelTime>0:00:12</RelTime>" }
        reply += "</u:\(action)Response></s:Body></s:Envelope>"
        if action == "SetAVTransportURI", Self.failFirstSet {
            Self.failFirstSet = false
            status = 500
            reply = "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><s:Fault><detail><UPnPError><errorCode>705</errorCode><errorDescription>Transport locked</errorDescription></UPnPError></detail></s:Fault></s:Body></s:Envelope>"
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/xml"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

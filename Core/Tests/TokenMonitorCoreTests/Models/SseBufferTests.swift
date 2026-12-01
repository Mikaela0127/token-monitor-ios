import Testing
@testable import TokenMonitorCore

/// Port of android/core/src/test/.../SseBufferTest.kt, plus the line handling it relies on.
@Suite struct SseBufferTests {
    @Test func assemblesEventsSplitAcrossChunksAndSkipsHeartbeats() throws {
        var buffer = SseBuffer()
        #expect(buffer.append(": hb\n\n").isEmpty)
        let first = buffer.append("event: snapshot\ndata: {\"type\":\"stats\",\"stats\":")
        #expect(first.isEmpty)
        let second = buffer.append("{\"periods\":{\"today\":{\"totalTokens\":3}}}}\n\n")
        try #require(second.count == 1)
        #expect(second[0].event == "snapshot")
        let outcome = HubResponses.classifySse(event: second[0].event, data: second[0].data)
        guard case .stats(let snapshot)? = outcome else {
            Issue.record("expected stats, got \(String(describing: outcome))")
            return
        }
        #expect(snapshot.today.totalTokens == 3)
    }

    @Test func crlfMultiLineDataAndDefaultEventName() {
        var buffer = SseBuffer()
        let events = buffer.append("data: a\r\ndata:b\r\nid: 7\r\n\r\nevent: stats\rdata:  c\r\r")
        #expect(events == [SseEvent(event: "message", data: "a\nb"), SseEvent(event: "stats", data: " c")])
    }

    @Test func blocksWithoutDataAreDropped() {
        var buffer = SseBuffer()
        #expect(buffer.append("event: ping\n\nretry: 10\n\n").isEmpty)
        #expect(buffer.append("data\n\n") == [SseEvent(event: "message", data: "")])
    }

    @Test func eventsArriveOnlyOnceTheBlankLineDoes() {
        var buffer = SseBuffer()
        #expect(buffer.append("event: freshness\ndata: {}\n").isEmpty)
        #expect(buffer.append("\n") == [SseEvent(event: "freshness", data: "{}")])
        #expect(buffer.append("").isEmpty)
    }
}

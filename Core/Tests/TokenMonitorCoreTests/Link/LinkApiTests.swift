import Testing
@testable import TokenMonitorCore

private let hubId = "0123456789abcdef"

private let pairBody = """
    {"ok":true,"token":"tmk_abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG",
     "hub":{"id":"\(hubId)","name":"Studio Mac","port":17321,"addresses":["192.168.1.5","10.0.0.8"]},
     "device":{"id":"android-abc","name":"Pixel 9"}}
    """

// MARK: - Ported from LinkApiTest.kt

@Suite struct LinkApiTests {
    @Test func buildsThePairRequestBody() {
        #expect(
            pairRequestBody(code: "123456", deviceId: "android-abc", deviceName: "Pixel 9", platform: "android")
                == #"{"code":"123456","deviceId":"android-abc","deviceName":"Pixel 9","platform":"android"}"#
        )
        // Values containing JSON syntax must be escaped by the builder, not spliced in.
        let escaped = pairRequestBody(code: "1\"2", deviceId: "a\\b", deviceName: "line\nbreak")
        #expect(escaped.contains(#""code":"1\"2""#))
        #expect(escaped.contains(#""deviceId":"a\\b""#))
    }

    @Test func classifiesPairSuccess() throws {
        guard case .paired(let token, let hub) = classifyPairResponse(status: 200, body: pairBody) else {
            Issue.record("expected .paired")
            return
        }
        #expect(token.hasPrefix("tmk_"))
        #expect(hub.id == hubId)
        #expect(hub.name == "Studio Mac")
        #expect(hub.port == 17321)
        #expect(hub.addresses == ["192.168.1.5", "10.0.0.8"])

        let success = try #require(parsePairSuccess(status: 200, body: pairBody))
        #expect(success.deviceId == "android-abc")
        #expect(success.deviceName == "Pixel 9")
    }

    @Test func classifiesPairErrors() {
        #expect(
            classifyPairResponse(status: 401, body: #"{"error":"invalid_code","attemptsRemaining":5}"#)
                == .invalidCode(attemptsRemaining: 5)
        )
        #expect(
            classifyPairResponse(status: 401, body: #"{"error":"invalid_code"}"#)
                == .invalidCode(attemptsRemaining: nil)
        )
        #expect(classifyPairResponse(status: 404, body: #"{"error":"pairing_inactive"}"#) == .inactive)
        #expect(classifyPairResponse(status: 410, body: #"{"error":"pairing_expired"}"#) == .expired)
        #expect(classifyPairResponse(status: 429, body: #"{"error":"pairing_locked"}"#) == .locked)
        #expect(classifyPairResponse(status: 400, body: #"{"error":"bad_request"}"#) == .badRequest)
        #expect(classifyPairResponse(status: 413, body: #"{"error":"payload_too_large"}"#) == .badRequest)
        #expect(classifyPairResponse(status: 503, body: #"{"error":"hub_stopping"}"#) == .unreachable)
        #expect(classifyPairResponse(status: 200, body: #"{"ok":true}"#) == .malformed)
        #expect(classifyPairResponse(status: 200, body: "not json") == .malformed)
    }

    @Test func requiresAValidHubIdentityInThePairResponse() {
        #expect(
            classifyPairResponse(
                status: 200,
                body: #"{"ok":true,"token":"tmk_x","hub":{"id":"nope","name":"x","port":1,"addresses":[]}}"#
            ) == .malformed
        )
        #expect(
            classifyPairResponse(
                status: 200,
                body: #"{"ok":true,"token":"not-a-token","hub":{"id":"\#(hubId)","name":"x","port":1,"addresses":[]}}"#
            ) == .malformed
        )
    }

    @Test func parsesLinkStatus() throws {
        let status = try #require(
            parseLinkStatus(
                status: 200,
                body: """
                    {"ok":true,"hub":{"id":"\(hubId)","name":"Desk","port":17321,"addresses":["192.168.1.5"]},
                        "role":"device","link":{"id":"android-abc","name":"Pixel 9","platform":"android","createdAt":"x"}}
                    """
            )
        )
        #expect(status.hub.id == hubId)
        #expect(status.role == "device")
        #expect(status.linkId == "android-abc")
        #expect(parseLinkStatus(status: 404, body: #"{"error":"not_found"}"#) == nil)
        #expect(parseLinkStatus(status: 200, body: "nope") == nil)
    }

    @Test func roundTripsThePersistedBinding() {
        let binding = HubLinkBinding(
            hubId: hubId,
            hubName: "Studio Mac",
            port: 17321,
            candidates: ["192.168.1.5:17321", "10.0.0.8:17321"],
            pairedAt: "2026-11-06T13:30:00.000Z"
        )
        let encoded = HubLinkBindingJson.encode(binding)
        #expect(!encoded.contains("tmk_"))
        #expect(HubLinkBindingJson.decode(encoded) == binding)
    }

    @Test func toleratesUnknownBindingKeysAndNormalizesCandidates() throws {
        let decoded = try #require(
            HubLinkBindingJson.decode(
                """
                {"v":99,"hubId":"\(hubId)","hubName":"Desk","port":17321,
                    "candidates":["192.168.1.5:17321","bogus","10.0.0.8"],"pairedAt":"now","future":true}
                """
            )
        )
        #expect(decoded.hubName == "Desk")
        #expect(decoded.candidates == ["192.168.1.5:17321"])
        #expect(HubLinkBindingJson.decode(nil) == nil)
        #expect(HubLinkBindingJson.decode("{}") == nil)
        #expect(HubLinkBindingJson.decode(#"{"hubId":"nope","port":17321}"#) == nil)
        #expect(HubLinkBindingJson.decode(#"{"hubId":"\#(hubId)","port":0}"#) == nil)
    }

    @Test func backoffGoesOneTwoFiveTenThirtyThenCapsAndResets() {
        var backoff = ReconnectBackoff()
        #expect(backoff.nextDelayMs() == 1_000)
        #expect(backoff.nextDelayMs() == 2_000)
        #expect(backoff.nextDelayMs() == 5_000)
        #expect(backoff.nextDelayMs() == 10_000)
        #expect(backoff.nextDelayMs() == 30_000)
        #expect(backoff.nextDelayMs() == 30_000)
        backoff.reset()
        #expect(backoff.nextDelayMs() == 1_000)
    }

    @Test func customBackoffStepsAreHonoured() {
        var backoff = ReconnectBackoff(stepsMs: [100, 200])
        #expect(backoff.nextDelayMs() == 100)
        #expect(backoff.nextDelayMs() == 200)
        #expect(backoff.nextDelayMs() == 200)
    }
}

// MARK: - Edge cases beyond the Android tests

@Suite struct LinkApiEdgeTests {
    private let token = "tmk_abcdefghijklmnopqrstuvwxyz0123456789ABCDEFG"

    @Test func defaultPlatformIsIos() {
        #expect(pairRequestBody(code: "1", deviceId: "d", deviceName: "n").hasSuffix(#""platform":"ios"}"#))
    }

    @Test func escapesControlCharactersLikeKotlinx() {
        let body = pairRequestBody(code: "\u{01}\u{08}\t\u{0C}\r\u{1F}", deviceId: "é", deviceName: "\u{7F}")
        #expect(body.hasPrefix(#"{"code":"\u0001\b\t\f\r\u001f","deviceId":"é","deviceName":"\#u{7F}""#))
    }

    @Test func tokenNeverAppearsInDescriptions() throws {
        let outcome = classifyPairResponse(status: 200, body: pairBody)
        let success = try #require(parsePairSuccess(status: 200, body: pairBody))
        for text in [
            String(describing: outcome), String(reflecting: outcome), "\(outcome)",
            String(describing: success), String(reflecting: success), "\(success)",
            String(describing: [success]), String(describing: Optional(outcome)),
        ] {
            #expect(!text.contains("tmk_"))
            #expect(!text.contains("abcdefghijklmnop"))
        }
        var dumped = ""
        dump(outcome, to: &dumped)
        dump(success, to: &dumped)
        #expect(!dumped.contains("abcdefghijklmnop"))
        #expect(dumped.contains("<redacted>"))
    }

    @Test func refusesTokensThatAreNotPrintableAscii() {
        let hub = #""hub":{"id":"\#(hubId)","name":"x","port":1,"addresses":[]}"#
        func classify(_ tokenJson: String) -> PairOutcome {
            classifyPairResponse(status: 200, body: #"{"token":\#(tokenJson),\#(hub)}"#)
        }
        #expect(classify(#""tmk_ok""#) == .paired(token: "tmk_ok", hub: HubIdentity(id: hubId, name: "x", port: 1, addresses: [])))
        #expect(classify(#""tmk_a\r\nX-Evil: 1""#) == .malformed)
        #expect(classify(#""tmk_a b""#) == .malformed)
        #expect(classify(#""tmk_é""#) == .malformed)
        #expect(classify("\"tmk_" + String(repeating: "a", count: 600) + "\"") == .malformed)
        #expect(classify(#"{"v":"tmk_a"}"#) == .malformed)
        #expect(classify(#"["tmk_a"]"#) == .malformed)
        #expect(classify("null") == .malformed)
        #expect(classify("1") == .malformed)
        #expect(classify(#""TMK_a""#) == .malformed)
        // Android accepts a bare prefix; an empty token body is refused here.
        #expect(classify(#""tmk_""#) == .malformed)
        #expect(parsePairSuccess(status: 200, body: #"{"token":"tmk_",\#(hub)}"#) == nil)
    }

    @Test func otherStatusesAreMalformed() {
        #expect(classifyPairResponse(status: 302, body: "") == .malformed)
        #expect(classifyPairResponse(status: 403, body: "") == .malformed)
        #expect(classifyPairResponse(status: 600, body: "") == .malformed)
        #expect(classifyPairResponse(status: 500, body: "") == .unreachable)
        #expect(classifyPairResponse(status: 201, body: pairBody) != .malformed)
    }

    @Test func readsIntegersStrictly() {
        func attempts(_ json: String) -> PairOutcome {
            classifyPairResponse(status: 401, body: #"{"attemptsRemaining":\#(json)}"#)
        }
        #expect(attempts("3") == .invalidCode(attemptsRemaining: 3))
        #expect(attempts(#""3""#) == .invalidCode(attemptsRemaining: 3))
        #expect(attempts("-1") == .invalidCode(attemptsRemaining: -1))
        #expect(attempts("3.5") == .invalidCode(attemptsRemaining: nil))
        #expect(attempts("1e3") == .invalidCode(attemptsRemaining: nil))
        #expect(attempts(#""+3""#) == .invalidCode(attemptsRemaining: nil))
        #expect(attempts(#"" 3""#) == .invalidCode(attemptsRemaining: nil))
        #expect(attempts("2147483648") == .invalidCode(attemptsRemaining: nil))
        #expect(attempts("null") == .invalidCode(attemptsRemaining: nil))
        #expect(attempts("true") == .invalidCode(attemptsRemaining: nil))
    }

    @Test func hubIdentityKeepsAtMostFourDistinctIpv4Addresses() {
        let body = #"""
            {"token":"\#(token)","hub":{"id":"\#(hubId)","port":"17321","addresses":
            [" 10.0.0.1 ","10.0.0.1","fd00::1","010.0.0.2",null,7,"10.0.0.3","10.0.0.4","10.0.0.5","10.0.0.6"]}}
            """#
        guard case .paired(_, let hub) = classifyPairResponse(status: 200, body: body) else {
            Issue.record("expected .paired")
            return
        }
        #expect(hub.name == "Token Monitor")
        #expect(hub.port == 17321)
        #expect(hub.addresses == ["10.0.0.1", "10.0.0.3", "10.0.0.4", "10.0.0.5"])
    }

    @Test func hubPortMustBeInRange() {
        for port in ["0", "65536", "-1", "\"x\"", "null", "1.0"] {
            let body = #"{"token":"\#(token)","hub":{"id":"\#(hubId)","port":\#(port)}}"#
            #expect(classifyPairResponse(status: 200, body: body) == .malformed)
        }
    }

    @Test func linkStatusWithoutLinkOrRole() throws {
        let status = try #require(
            parseLinkStatus(status: 204, body: #"{"hub":{"id":"\#(hubId)","port":1},"link":{"id":""}}"#)
        )
        #expect(status.role == "")
        #expect(status.linkId == nil)
        #expect(parseLinkStatus(status: 200, body: #"{"hub":{"id":"\#(hubId)"}}"#) == nil)
        #expect(parseLinkStatus(status: 200, body: "[]") == nil)
    }

    @Test func bindingDecodeBoundsAndCleans() throws {
        let many = (1...12).map { "\"10.0.0.\($0):1\"" }.joined(separator: ",")
        let decoded = try #require(
            HubLinkBindingJson.decode(
                #"{"hubId":" \#(hubId.uppercased()) ","hubName":"‮ ","port":"80","candidates":[\#(many)],"pairedAt":" x "}"#
            )
        )
        #expect(decoded.hubId == hubId)
        #expect(decoded.hubName == "Token Monitor")
        #expect(decoded.port == 80)
        #expect(decoded.candidates.count == maxLinkCandidates)
        #expect(decoded.pairedAt == "x")
        #expect(HubLinkBindingJson.decode("  \n") == nil)
        #expect(HubLinkBindingJson.decode("[]") == nil)
    }

    @Test func bindingEncodingIsStable() {
        let binding = HubLinkBinding(hubId: hubId, hubName: "A \"B\"", port: 1, candidates: [], pairedAt: "t")
        #expect(
            HubLinkBindingJson.encode(binding)
                == #"{"v":1,"hubId":"\#(hubId)","hubName":"A \"B\"","port":1,"pairedAt":"t","candidates":[]}"#
        )
    }
}

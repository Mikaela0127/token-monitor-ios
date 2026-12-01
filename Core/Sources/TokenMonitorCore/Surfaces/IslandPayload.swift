import Foundation

public enum IslandPayload {
    public static func json(_ snapshot: StatsSnapshot, focusProtocol: Int) -> String? {
        guard focusProtocol == 2 || focusProtocol == 3 else { return nil }
        let tokens = Format.compactTokens(snapshot.today.totalTokens)
        let cost = Format.costUsd(snapshot.today.costUsd)
        let meter = snapshot.meteredWindows().first
        var writer = JSONWriter()
        writer.object { root in
            root.objectField("param_v2") { v2 in
                v2.field("protocol", 1)
                v2.field("business", "token_usage")
                v2.field("updatable", true)
                v2.field("reopen", "reopen")
                v2.field("islandFirstFloat", false)
                v2.field("enableFloat", false)
                v2.field("filterWhenNoPermission", false)
                v2.field("aodTitle", tokens)
                if focusProtocol == 2 {
                    v2.field("ticker", tokens)
                }
                if focusProtocol == 3 {
                    v2.objectField("param_island") { island in
                        writeIsland(&island, tokens: tokens)
                    }
                }
                v2.objectField("baseInfo") { base in
                    writeBaseInfo(&base, tokens: tokens, cost: cost, meter: meter)
                }
                if let meter {
                    v2.objectField("progressInfo") { progress in
                        progress.field("progress", min(max(SurfacesCompat.roundToInt(meter.usedPercent), 0), 100))
                        progress.field("colorProgress", "#22C55E")
                        progress.field("colorProgressEnd", "#22C55E")
                    }
                }
            }
        }
        return writer.text
    }

    private static func writeIsland(_ island: inout JSONWriter, tokens: String) {
        island.field("islandProperty", 1)
        island.objectField("bigIslandArea") { big in
            big.objectField("imageTextInfoLeft") { left in
                left.field("type", 1)
                left.objectField("picInfo") { pic in
                    pic.field("type", 1)
                }
                left.objectField("textInfo") { text in
                    text.field("title", tokens)
                    text.field("useHighLight", false)
                }
            }
        }
        island.objectField("smallIslandArea") { small in
            small.objectField("picInfo") { pic in
                pic.field("type", 1)
            }
        }
    }

    private static func writeBaseInfo(
        _ base: inout JSONWriter,
        tokens: String,
        cost: String,
        meter: MeteredWindow?
    ) {
        guard let meter else {
            base.field("type", 1)
            base.field("title", tokens)
            base.field("content", cost)
            base.field("colorTitle", "#22C55E")
            return
        }
        let title = ModelsCompat.take(
            [meter.provider, meter.label]
                .filter { !ModelsCompat.isBlank($0) }
                .joined(separator: " "),
            40
        )
        let percent = "\(max(SurfacesCompat.roundToInt(meter.usedPercent), 0))%"
        base.field("type", 2)
        base.field("title", title)
        base.field("content", percent)
        base.field("colorTitle", "#22C55E")
    }
}

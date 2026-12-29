import SanjayaVideo
import Testing

@Test func ranksUnsortedSamples() {
    let summary = LatencySummary((1...100).reversed().map(Double.init))
    #expect(summary?.p50 == 50)
    #expect(summary?.p95 == 95)
    #expect(summary?.max == 100)
}

@Test func oneSlowFrameOfTwentyShowsInMaxOnly() {
    let summary = LatencySummary(Array(repeating: 4, count: 19) + [90])
    #expect(summary?.p95 == 4)
    #expect(summary?.max == 90)
}

@Test func smallAndEmptySets() {
    #expect(LatencySummary([7])?.p95 == 7)
    #expect(LatencySummary([]) == nil)
}

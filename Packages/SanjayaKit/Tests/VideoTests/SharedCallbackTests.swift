import Dispatch
import SanjayaVideo
import Testing

/// A long session calls it for every picture. On a dispatch queue, because its stack is small.
@Test func aCallbackSurvivesALongSession() async {
    let callback = SharedCallback()
    await withCheckedContinuation { done in
        DispatchQueue(label: "calls").async {
            callback.set {}
            for _ in 0..<200_000 { callback() }
            done.resume()
        }
    }
}

@Test func onlyTheLastCallbackIsCalled() async {
    await confirmation(expectedCount: 1) { called in
        let callback = SharedCallback()
        callback()
        callback.set { Issue.record("replaced") }
        callback.set { called() }
        callback()
        callback.set(nil)
        callback()
    }
}

import SanjayaInput
import Testing

@Test(arguments: [
    ("Hey Sanjaya, close Notes", "close Notes"), ("Hi Sanjay, can you close Notes?", "can you close Notes?"),
    ("Hey Sanjaya notes close karo", "notes close karo"),
    ("हे संजय नोट्स बंद करो", "नोट्स बंद करो"), ("హే సంజయ, నోట్స్ మూసెయ్యి", "నోట్స్ మూసెయ్యి"),
])
func aGreetingIsTakenOff(said: String, request: String) {
    #expect(SpokenRequest.withoutGreeting(said) == request)
}

@Test(arguments: [
    "Close Notes.", "notes close karo", "Hey", "Hey Sanjaya", "say hi to Sanjay", "Sanjay ko message bhejo", "संजय को मैसेज भेजो", "hello world", "write  two  spaces",
])
func everythingElseStaysAsItWasSaid(said: String) {
    #expect(SpokenRequest.withoutGreeting(said) == said)
}

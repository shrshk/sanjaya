import SanjayaInput
import Testing

@Test(arguments: [
    // English, with and without the name.
    ("Hey Sanjaya, close Notes", "close Notes"), ("Hey Sanjay, can you close Notes?", "can you close Notes?"),
    ("Sanjaya open Safari", "open Safari"), ("Close Notes.", "Close Notes."), ("scroll down", "scroll down"),
    // Hindi and Telugu, in the ways the recognizers wrote them down.
    ("notes close karo", "close Notes"), ("Notes close करो.", "close Notes"), ("Notes बंद करो.", "close Notes"),
    ("नोट्स बंद कर दो", "close Notes"), ("नोट्स क्लोज़ करो", "close Notes"), ("Safari खोलो", "open Safari"), ("सफारी को खोलो", "open Safari"),
    ("कैलेंडर खोलो।", "open Calendar"), ("Notes close చేయి.", "close Notes"), ("Notes ఓపెన్ చేయి.'", "open Notes"), ("నోట్స్ మూసెయ్యి", "close Notes"),
    ("Hey Sanjaya notes open Chey", "open Notes"), ("Notes close Caro", "close Notes"), ("संजय नोट्स बंद करो", "close Notes"),
    ("Linear close karo", "close Linear"),
])
func requestsBecomeWhatSkyfallKnows(said: String, request: String) {
    #expect(SpokenRequest.tidied(said, apps: ["Linear", "Notes"]) == request)
}

/// These must never turn into closing something.
@Test(arguments: [
    "notes close mat karo", "Notes बंद मत करो", "Notes close nahi", "notes close cheyyaku", "नोट्स बंद नहीं करो", "window close karo",
    "North's close చేయి.", "नीचे स्क्रॉल करो", "Hey", "type notes close karo in the note",
])
func otherRequestsStayAsTheyAre(said: String) {
    #expect(SpokenRequest.tidied(said, apps: ["Linear", "Notes"]) == said)
}

@Test func aNameAloneIsNotLost() { #expect(SpokenRequest.tidied("Hey Sanjaya", apps: []) == "Hey Sanjaya") }

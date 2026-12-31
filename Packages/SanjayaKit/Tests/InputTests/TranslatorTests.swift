import Foundation
import Testing
@testable import SanjayaInput

@Test(arguments: [
    (" Don 't close the notes", "Don't close the notes"), (" Go to the Inbox tab .", "Go to the Inbox tab."),
    (" Type \" hello \" into the search field", "Type \"hello\" into the search field"), (" What tabs are open <unk>", "What tabs are open"),
])
func englishIsTidied(raw: String, tidy: String) { #expect(TranslatedRequest.tidied(raw) == tidy) }

@Test(arguments: [("Notes close చేయి.", "Notes close చేయి"), ("नोट्स\tबंद\nकरो।", "नोट्स बंद करो"), ("क्या खुला है?", "क्या खुला है?"), (" . ", "")])
func theFullStopIsLeftOut(said: String, asked: String) { #expect(TranslatedRequest.asked(said) == asked) }

@Test(arguments: [
    ("నోట్స్ మూయకు", "Close Notes"), ("విండో మూయకు", "Close the Window"), ("నోట్స్ తెరవకు", "Notes Unlock"), ("మెసేజ్ పంపొద్దు", "Send a message"),
    ("ఈ ఫైల్ తొలగించవద్దు.", "Delete this file"), ("मेल मत भेजो", "Send the mail"), ("notes close mat karo", "Close notes"),
])
func aLostNotIsNoticed(said: String, english: String) {
    #expect(!TranslatedRequest.keepsNot(said, in: english))
    #expect(!TranslatedRequest.keepsNot(said.decomposedStringWithCanonicalMapping, in: english))
}

@Test(arguments: [
    ("నోట్స్ మూయకు", "Don't close Notes"), ("నోట్స్ మూసెయ్యి", "Close Notes"), ("అమ్మకు మెసేజ్ పంపు", "Send a message to Mom"),
    ("वापस जाओ", "Go back"), ("यह फाइल मत हटाओ", "Do not delete this file"), ("కాపీ చెయ్యి", "Copy"),
])
func otherRequestsAreTrusted(said: String, english: String) { #expect(TranslatedRequest.keepsNot(said, in: english)) }

#if os(macOS)
/// Stands in for the real helper: a script with the same manners.
private func helper(_ script: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "translator-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let program = folder.appending(path: "translate")
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    return folder
}

@Test func requestsAreAnsweredInTurn() throws {
    let folder = try helper("echo ready; while read line; do echo \" $line .\"; done")
    defer { try? FileManager.default.removeItem(at: folder) }
    let translator = try #require(Translator(folder: folder))
    #expect(translator.english(for: "एक", language: "hi") == "hi एक.")
    #expect(translator.english(for: "two\nlines", language: "te") == "te two lines.")
    translator.stop()
    #expect(translator.english(for: "again", language: "hi") == "hi again.")
}

@Test func aHelperThatEndsOrHangsIsNoAnswer() throws {
    for script in ["exit 1", "echo ready; exit 0", "echo ready; read line; exit 1", "sleep 5", "echo ready; sleep 5"] {
        let folder = try helper(script)
        defer { try? FileManager.default.removeItem(at: folder) }
        let translator = try #require(Translator(folder: folder, patience: 300))
        translator.start()
        #expect(translator.english(for: "x", language: "hi") == nil, "\(script)")
        #expect(translator.english(for: "x", language: "hi") == nil, "\(script), once more")
    }
}

@Test func thereIsNoTranslatorWithoutItsFiles() { #expect(Translator(folder: URL(filePath: "/nowhere")) == nil) }

/// With the real model, when Tools/get-translation.sh has been run.
@Test func realRequests() throws {
    let folder = URL(filePath: #filePath).appending(path: "../../../../../build/translate/Translate").standardizedFileURL
    guard let translator = Translator(folder: folder, patience: 10_000) else { return }
    #expect(translator.english(for: "नोट्स बंद मत करो", language: "hi") == "Don't close the notes")
    #expect(translator.english(for: "Notes క్లోజ్ చెయ్యి", language: "te") == "Close Notes")
    #expect(translator.english(for: "Notes close చేయి.", language: "te") == "Close Notes")
    #expect(translator.english(for: "యూట్యూబ్‌లో పిల్లుల కోసం వెతుకు", language: "te")?.lowercased().contains("cats") == true)
}
#endif

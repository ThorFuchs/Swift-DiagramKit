// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import DiagramKit

@Test func colorsReadAndWriteHex() throws {
    #expect(DiagramColor(hex: "#0b6e75")?.hex == "#0B6E75")
    #expect(DiagramColor(hex: "abc")?.hex == "#AABBCC")
    #expect(DiagramColor(hex: "#11223380")?.hex == "#11223380")
    #expect(DiagramColor(hex: "#11223380")?.opaqueHex == "#112233")
    #expect(DiagramColor(hex: "#12345") == nil)
    #expect(DiagramColor(hex: "red") == nil)
}

@Test func styleIsPartOfTheRequestAndDecodesWithout() throws {
    let plain = DiagramRequest(language: .mermaid, source: "graph TD; A-->B")
    var styled = plain
    styled.style = DiagramStyle(fontFamily: "Literata", ink: DiagramColor(hex: "#222222"),
                                palette: [DiagramColor(hex: "#0B6E75")!, DiagramColor(hex: "#D55E00")!])
    #expect(plain != styled)
    #expect(Set([plain, styled]).count == 2)
    let data = try JSONEncoder().encode(styled)
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: data) == styled)
    // Requests written before styles existed still decode.
    let old = #"{"language":"mermaid","source":"graph TD; A-->B","appearance":"light"}"#
    #expect(try JSONDecoder().decode(DiagramRequest.self, from: Data(old.utf8)) == plain)
}

@Test func styleValidationRejectsWhatEnginesCannotQuote() throws {
    try DiagramStyle(fontFamily: "Source Serif 4", fontSize: 12).validate()
    try DiagramStyle().validate()
    #expect(DiagramStyle().isEmpty)
    for family in ["", " Literata", "Lit\"erata", "a;b", "x{y}", "a\nb", String(repeating: "a", count: 101)] {
        #expect(throws: DiagramError.self) { try DiagramStyle(fontFamily: family).validate() }
    }
    #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: 0).validate() }
    #expect(throws: DiagramError.self) { try DiagramStyle(fontSize: .infinity).validate() }
    #expect(throws: DiagramError.self) { try DiagramStyle(palette: [DiagramColor(hex: "#000")!]).validate() }
}

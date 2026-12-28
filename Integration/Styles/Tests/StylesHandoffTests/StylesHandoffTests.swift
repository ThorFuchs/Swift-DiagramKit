// SPDX-License-Identifier: Apache-2.0
// Swift-Styles resolves a role to an exact face and converts CSS px to points once;
// DiagramKit carries the display name and the points as they are.
import DesignTokens
import DiagramKit
import Fonts
import Foundation
import Testing
import Typography

private let sourceSansRegular = "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6"
private let cascadiaRegular = "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1"

/// Swift-Fonts and the resolver of Swift-Typography read the same catalogue. Which one depends on the
/// release of Swift-Fonts that SwiftPM chose.
@Test func oneReleasedFontCatalog() throws {
    let commit = try FontCatalog.bundled().catalogCommit
    #expect(commit.wholeMatch(of: /[0-9a-f]{40}/) != nil, "\(commit)")
    #expect(try FaceResolver.bundled().projection.catalogCommit == commit)
}

@Test func resolvedRolesReachDiagramKitUnchanged() throws {
    let theme: Theme = try DTCGResolver.typographyCandidate().resolve()
    let bindings = try FontBindings.candidate()
    let resolver = try FaceResolver.bundled()

    let body = try theme.resolveTypography("font.body", bindings: bindings, resolver: resolver)
    #expect(body.request.size == 16 && body.request.unit == .cssPixel && body.sizePoints == 12)
    #expect(body.face.sha256 == sourceSansRegular)
    let bodyStyle = DiagramStyle(fontFamily: body.style.fontFamily, fontSize: body.sizePoints)
    #expect(bodyStyle == DiagramStyle(fontFamily: "Source Sans 3", fontSize: 12))

    let code = try theme.resolveTypography("font.code", bindings: bindings, resolver: resolver)
    #expect(code.face.sha256 == cascadiaRegular)
    let codeStyle = DiagramStyle(fontFamily: code.style.fontFamily, fontSize: code.sizePoints)
    #expect(codeStyle == DiagramStyle(fontFamily: "Cascadia Mono", fontSize: 10.5))

    var requests: Set<DiagramRequest> = []
    for style in [bodyStyle, codeStyle] {
        try style.validate()
        let request = DiagramRequest(language: .mermaid, source: "graph TD; A-->B", style: style)
        let decoded = try JSONDecoder().decode(DiagramRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded == request && decoded.style?.fontSize == style.fontSize)
        requests.insert(request)
    }
    #expect(requests.count == 2)

    for role in try theme.resolveTypography(bindings: bindings, resolver: resolver) {
        try DiagramStyle(fontFamily: role.style.fontFamily, fontSize: role.sizePoints).validate()
    }
}

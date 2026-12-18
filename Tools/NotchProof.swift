import AppKit
import Vision

// Use visible text on the disposable Mac runner. The island is a custom
// panel, so System Events cannot reliably enumerate its controls.
let args = CommandLine.arguments
if args[1] == "scroll" {
    for _ in 0..<24 {
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                wheel1: -10, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
        usleep(22000)
    }
} else {
    let request = VNRecognizeTextRequest()
    request.usesLanguageCorrection = false
    request.customWords = ["All providers", "Sample", "Back"]
    let screen = CGDisplayBounds(CGMainDisplayID())
    try VNImageRequestHandler(url: URL(fileURLWithPath: args[1]), options: [:]).perform([request])
    for result in request.results ?? [] {
        guard let label = result.topCandidates(1).first,
              let range = label.string.range(of: args[2], options: .caseInsensitive) else { continue }
        let box = (try? label.boundingBox(for: range))?.boundingBox ?? result.boundingBox
        let x = Int(box.midX * screen.width), y = Int((1 - box.midY) * screen.height)
        guard y < 150, abs(x - Int(screen.midX)) < 350 else { continue }
        if args[2] == "Sample" && (y < 30 || x < Int(screen.midX)) { continue }
        print("\(x),\(y)")
        exit(0)
    }
    exit(1)
}

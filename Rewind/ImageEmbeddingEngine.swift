@preconcurrency import Vision
import CoreGraphics

enum ImageEmbeddingEngine {
    static func featurePrint(for image: CGImage) async -> Data? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let request = VNGenerateImageFeaturePrintRequest()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                guard (try? handler.perform([request])) != nil,
                      let obs = request.results?.first as? VNFeaturePrintObservation,
                      let data = try? NSKeyedArchiver.archivedData(
                          withRootObject: obs,
                          requiringSecureCoding: true
                      ) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }

    static func distance(from a: Data, to b: Data) -> Float? {
        guard let obsA = try? NSKeyedUnarchiver.unarchivedObject(
                  ofClass: VNFeaturePrintObservation.self, from: a),
              let obsB = try? NSKeyedUnarchiver.unarchivedObject(
                  ofClass: VNFeaturePrintObservation.self, from: b)
        else { return nil }
        var dist: Float = 0
        try? obsA.computeDistance(&dist, to: obsB)
        return dist
    }
}

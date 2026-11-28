import CoreGraphics
import Foundation
import Vision

/// 人脸、二维码、条形码(Vision，本地)。和文字识别分开，设置里可以单独关掉。
nonisolated enum FaceDetectionService {
    static func detect(_ image: CGImage, faces: Bool, codes: Bool) throws -> [Detection] {
        guard faces || codes else { return [] }
        var requests: [VNRequest] = []
        let faceRequest = VNDetectFaceRectanglesRequest()
        let codeRequest = VNDetectBarcodesRequest()
        faceRequest.useCPUOnSimulator()
        codeRequest.useCPUOnSimulator()
        if faces { requests.append(faceRequest) }
        if codes { requests.append(codeRequest) }
        try VNImageRequestHandler(cgImage: image, orientation: .up).perform(requests)

        var out: [Detection] = []
        if faces {
            for face in faceRequest.results ?? [] {
                // Vision 的人脸框只到眉毛，往上多盖一些额头和头发，两侧也放宽
                let r = OCRPage.toTopLeft(face.boundingBox, roi: CGRect(x: 0, y: 0, width: 1, height: 1))
                let expanded = CGRect(x: r.minX - r.width * 0.14, y: r.minY - r.height * 0.32,
                                      width: r.width * 1.28, height: r.height * 1.48)
                let confidence: Confidence = face.confidence >= 0.6 ? .high : .review
                out.append(Detection(kind: .face, confidence: confidence, rect: clampUnit(expanded),
                                     reason: confidence == .high ? "检测到人脸" : "可能是人脸，请确认"))
            }
        }
        if codes {
            for code in codeRequest.results ?? [] {
                let r = OCRPage.toTopLeft(code.boundingBox, roi: CGRect(x: 0, y: 0, width: 1, height: 1))
                let pad = max(r.width, r.height) * 0.06
                let isMatrix = [VNBarcodeSymbology.qr, .aztec, .dataMatrix, .microQR].contains(code.symbology)
                out.append(Detection(kind: isMatrix ? .qrCode : .barcode, confidence: .high,
                                     rect: clampUnit(r.insetBy(dx: -pad, dy: -pad)),
                                     reason: isMatrix ? "二维码可能包含链接或身份信息" : "条形码"))
            }
        }
        return out
    }
}

nonisolated func clampUnit(_ r: CGRect) -> CGRect {
    let minX = max(0, r.minX), minY = max(0, r.minY)
    let maxX = min(1, r.maxX), maxY = min(1, r.maxY)
    return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
}

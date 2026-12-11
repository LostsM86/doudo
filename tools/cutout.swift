import Foundation
import Vision
import AppKit
import CoreImage

// 用法: cutout <输入图片> <输出png>
// 用 macOS Vision 的主体分割能力把猫从背景里抠出来

guard CommandLine.arguments.count >= 3 else {
    FileHandle.standardError.write("usage: cutout <input> <output.png>\n".data(using: .utf8)!)
    exit(2)
}

let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])

do {
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(url: input, options: [:])
    try handler.perform([request])

    guard let result = request.results?.first else {
        FileHandle.standardError.write("no foreground instance found\n".data(using: .utf8)!)
        exit(3)
    }

    let buffer = try result.generateMaskedImage(
        ofInstances: result.allInstances,
        from: handler,
        croppedToInstancesExtent: true
    )

    let ciImage = CIImage(cvPixelBuffer: buffer)
    let context = CIContext()
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
        FileHandle.standardError.write("render failed\n".data(using: .utf8)!)
        exit(4)
    }

    let bitmap = NSBitmapImageRep(cgImage: cgImage)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write("encode failed\n".data(using: .utf8)!)
        exit(5)
    }
    try png.write(to: output)
    print("cutout ok: \(cgImage.width)x\(cgImage.height) -> \(output.path)")
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(1)
}

import Foundation
import AppKit
import CoreGraphics

func loadRGBA(_ path: String) -> (w: Int, h: Int, data: [UInt8])? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    let w = cg.width, h = cg.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, data)
}

func alphaBBox(_ w: Int, _ h: Int, _ data: [UInt8], threshold: UInt8 = 8) -> (Int, Int, Int, Int)? {
    var minX = w, minY = h, maxX = -1, maxY = -1
    for y in 0..<h {
        for x in 0..<w {
            let a = data[(y * w + x) * 4 + 3]
            if a > threshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    if maxX < 0 { return nil }
    return (minX, minY, maxX - minX + 1, maxY - minY + 1)
}

func savePNG(_ cg: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: cg)
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: path))
    }
}

func crop(_ path: String, _ out: String, pad: Int = 0, maxDim: Int = 0) {
    guard let (w, h, data) = loadRGBA(path) else { print("load failed"); exit(1) }
    guard let bb = alphaBBox(w, h, data) else { print("empty"); exit(1) }
    let rect = CGRect(x: bb.0, y: bb.1, width: bb.2, height: bb.3)
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    guard let cropped = cg.cropping(to: rect) else { print("crop failed"); exit(1) }
    var outCG = cropped
    if pad > 0 {
        let nw = cropped.width + pad * 2, nh = cropped.height + pad * 2
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: nw, height: nh))
        ctx.draw(cropped, in: CGRect(x: pad, y: pad, width: cropped.width, height: cropped.height))
        outCG = ctx.makeImage()!
    }
    if maxDim > 0 && max(outCG.width, outCG.height) > maxDim {
        let scale = CGFloat(maxDim) / CGFloat(max(outCG.width, outCG.height))
        let nw = Int(CGFloat(outCG.width) * scale), nh = Int(CGFloat(outCG.height) * scale)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        outCG = ctx.makeImage()!
    }
    savePNG(outCG, out)
    print("\(out): \(outCG.width)x\(outCG.height) (bbox \(bb.2)x\(bb.3) at \(bb.0),\(bb.1) in \(w)x\(h))")
}


func matte(_ path: String, _ out: String, threshold: Int) {
    guard let (w, h, data) = loadRGBA(path) else { print("load failed"); exit(1) }
    var d = data
    let t = max(0, min(250, threshold))
    for i in stride(from: 0, to: d.count, by: 4) {
        let a = Int(d[i + 3])
        if a <= t {
            d[i] = 0; d[i + 1] = 0; d[i + 2] = 0; d[i + 3] = 0
        } else {
            let na = min(255, (a - t) * 255 / (255 - t))
            if na != a && a > 0 {
                d[i] = UInt8(min(255, Int(d[i]) * na / a))
                d[i + 1] = UInt8(min(255, Int(d[i + 1]) * na / a))
                d[i + 2] = UInt8(min(255, Int(d[i + 2]) * na / a))
                d[i + 3] = UInt8(na)
            }
        }
    }
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let provider = CGDataProvider(data: Data(d) as CFData),
          let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: w * 4, space: cs,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
        print("build failed"); exit(1)
    }
    savePNG(cg, out)
    print("\(out): matte threshold \(t)")
}

let args = CommandLine.arguments
if args.count >= 5 && args[1] == "matte" {
    matte(args[2], args[3], threshold: Int(args[4]) ?? 24)
    exit(0)
}

if args.count >= 3 && args[1] == "crop" {
    let pad = args.count >= 5 ? (Int(args[4]) ?? 0) : 0
    let maxDim = args.count >= 6 ? (Int(args[5]) ?? 0) : 0
    crop(args[2], args[3], pad: pad, maxDim: maxDim)
    exit(0)
}

if args.count >= 2 && args[1] == "info" {
    for p in args.dropFirst(2) {
        guard let (w, h, data) = loadRGBA(p) else { print("\(p): load failed"); continue }
        let corner = (0..<4).map { i -> UInt8 in
            switch i {
            case 0: return data[3]
            case 1: return data[((w - 1) * 4) + 3]
            case 2: return data[((h - 1) * w * 4) + 3]
            default: return data[((h * w - 1) * 4) + 3]
            }
        }
        let bb = alphaBBox(w, h, data).map { "\($0.2)x\($0.3)@\($0.0),\($0.1)" } ?? "none"
        print("\(p): \(w)x\(h) cornerAlpha=\(corner) bbox=\(bb)")
    }
    exit(0)
}

print("usage: imageprep info <files...> | imageprep crop <in> <out> [pad] [maxDim]")

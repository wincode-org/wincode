// catalog_loader.swift: the test app of compare mode's second part (docs/adr/0018-clean-room-catalog-compiler.md, section 3,
// rung 2). compare_simulator.py builds it, puts it into the Simulator and reads its answers.
//
// Started with the path of a request, it loads every image and colour that the request lists through UIKit's public API,
// writes down what it got, and stops. It judges nothing. Started without one, it stays open and shows nothing: then only its
// icon on the home screen matters. An app in the Simulator reads and writes the Mac's own files.
import UIKit

struct Request: Decodable {
    struct Load: Decodable {
        let number: Int
        let kind: String    // "image" or "colour", by name from a bundle's Assets.car, or "file", a PNG
        let path: String    // the bundle, or the file
        let name: String
        let scale: Double
    }

    let answers: String     // the file for the answers, one JSON object a line
    let bitmaps: String     // the folder for the pixels: <number>.raw and <number>.drawn
    let loads: [Load]
}

/// The bitmap drawn into 8-bit RGBA in sRGB, premultiplied, without scaling.
func drawn(_ bitmap: CGImage) -> Data? {
    var pixels = Data(count: bitmap.width * bitmap.height * 4)
    let done = pixels.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(
            data: bytes.baseAddress, width: bitmap.width, height: bitmap.height, bitsPerComponent: 8,
            bytesPerRow: bitmap.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return false }
        context.setBlendMode(.copy)
        context.interpolationQuality = .none
        context.draw(bitmap, in: CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        return true
    }
    return done ? pixels : nil
}

func describe(_ image: UIImage, _ load: Request.Load, _ bitmaps: URL) throws -> [String: Any] {
    guard let bitmap = image.cgImage else { return ["state": "no bitmap"] }
    try (bitmap.dataProvider?.data as Data?)?.write(to: bitmaps.appendingPathComponent("\(load.number).raw"))
    try drawn(bitmap)?.write(to: bitmaps.appendingPathComponent("\(load.number).drawn"))
    return [
        "state": "loaded", "scale": Double(image.scale), "width": bitmap.width, "height": bitmap.height,
        "bits_per_component": bitmap.bitsPerComponent, "bits_per_pixel": bitmap.bitsPerPixel,
        "bytes_per_row": bitmap.bytesPerRow, "bitmap_info": Int(bitmap.bitmapInfo.rawValue),
        "colour_space": bitmap.colorSpace?.name.map { $0 as String } ?? "without a name",
        "colour_model": Int(bitmap.colorSpace?.model.rawValue ?? -1),
    ]
}

func answer(_ load: Request.Load, _ bitmaps: URL) throws -> [String: Any] {
    let nothing = ["state": "nothing"]
    if load.kind == "file" {
        guard let image = UIImage(contentsOfFile: load.path) else { return nothing }
        return try describe(image, load, bitmaps)
    }
    guard let bundle = Bundle(path: load.path) else { return ["state": "no bundle"] }
    let traits = UITraitCollection(traitsFrom: [
        UITraitCollection(displayScale: CGFloat(load.scale)), UITraitCollection(userInterfaceIdiom: .phone),
        UITraitCollection(userInterfaceStyle: .light),
    ])
    if load.kind == "image" {
        guard let image = UIImage(named: load.name, in: bundle, compatibleWith: traits) else { return nothing }
        return try describe(image, load, bitmaps)
    }
    guard let colour = UIColor(named: load.name, in: bundle, compatibleWith: traits)?.resolvedColor(with: traits).cgColor
    else { return nothing }
    return [
        // As text: the shortest one that reads back as the same number.
        "state": "loaded", "components": (colour.components ?? []).map { "\(Double($0))" },
        "colour_space": colour.colorSpace?.name.map { $0 as String } ?? "without a name",
    ]
}

/// Answers one load after the other. Each begins with a line of its own, so that a load at which the app stops is known.
func answerAll(_ path: String) throws {
    let request = try JSONDecoder().decode(Request.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    FileManager.default.createFile(atPath: request.answers, contents: nil)
    let answers = try FileHandle(forWritingTo: URL(fileURLWithPath: request.answers))
    func write(_ line: [String: Any], _ number: Int) throws {
        let whole = line.merging(["number": number]) { old, _ in old }
        try answers.write(contentsOf: JSONSerialization.data(withJSONObject: whole, options: .sortedKeys) + Data("\n".utf8))
    }
    for load in request.loads {
        try write(["state": "begun"], load.number)
        try autoreleasepool {
            try write(answer(load, URL(fileURLWithPath: request.bitmaps)), load.number)
        }
    }
}

final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = UIViewController()
        window?.makeKeyAndVisible()
        if CommandLine.arguments.count > 1 {
            DispatchQueue.global().async {      // off the main thread, so that the system never sees an app that hangs
                do {
                    try answerAll(CommandLine.arguments[1])
                    exit(0)
                } catch {
                    print("catalog_loader: \(error)")
                    exit(1)
                }
            }
        }
        return true
    }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(AppDelegate.self))

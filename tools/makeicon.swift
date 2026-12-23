// Writes CurrencyPop.icns: a dollar coin with two swap arrows circling it.
// Run once after changing the mark:  swift tools/makeicon.swift
// The .icns is committed, so a normal build never needs this.
// The mark is SVG path data exported from Figma.

import SwiftUI

let deep = NSColor(srgbRed: 0x07 / 255, green: 0x46 / 255, blue: 0x3C / 255, alpha: 1)
let bright = NSColor(srgbRed: 0x22 / 255, green: 0xAD / 255, blue: 0x90 / 255, alpha: 1)

let coinAndArrows = """
<path d="M512 664C595.947 664 664 595.947 664 512C664 428.053 595.947 360 512 360C428.053 360 360 428.053 360 512C360 595.947 428.053 664 512 664Z" fill="#FFCB4F"/>
<path d="M256 443.4C269.561 392.765 297.834 347.29 337.244 312.726C376.653 278.163 425.427 256.063 477.398 249.223C529.369 242.382 582.201 251.109 629.211 274.299C676.222 297.488 715.299 334.099 741.5 379.5M658.1 369.3L741.5 379.5L751.7 296.1" stroke-width="54" stroke-linecap="round" stroke-linejoin="round" stroke="#FFFFFF"/>
<path d="M768 580.6C754.439 631.235 726.166 676.71 686.756 711.273C647.347 745.837 598.573 767.937 546.602 774.777C494.631 781.618 441.799 772.891 394.789 749.701C347.778 726.512 308.701 689.901 282.5 644.5M365.9 654.7L282.5 644.5L272.3 727.9" stroke-width="54" stroke-linecap="round" stroke-linejoin="round" stroke="#8DF0D6"/>
"""
let dollar = """
<path d="M506.684 620V404H520.522V620H506.684ZM540.013 477.406C539.45 471.219 536.947 466.409 532.503 462.978C528.116 459.491 521.844 457.747 513.688 457.747C508.288 457.747 503.788 458.45 500.188 459.856C496.588 461.263 493.888 463.203 492.088 465.678C490.288 468.097 489.359 470.881 489.303 474.031C489.191 476.619 489.697 478.897 490.822 480.866C492.003 482.834 493.691 484.578 495.884 486.097C498.134 487.559 500.834 488.853 503.984 489.978C507.134 491.103 510.678 492.088 514.616 492.931L529.466 496.306C538.016 498.163 545.553 500.638 552.078 503.731C558.659 506.825 564.172 510.509 568.616 514.784C573.116 519.059 576.519 523.981 578.825 529.55C581.131 535.119 582.313 541.363 582.369 548.281C582.313 559.194 579.556 568.559 574.1 576.378C568.644 584.197 560.797 590.188 550.559 594.35C540.378 598.512 528.088 600.594 513.688 600.594C499.231 600.594 486.631 598.428 475.888 594.097C465.144 589.766 456.791 583.184 450.828 574.353C444.866 565.522 441.8 554.356 441.631 540.856H481.625C481.963 546.425 483.453 551.066 486.097 554.778C488.741 558.491 492.369 561.303 496.981 563.216C501.65 565.128 507.05 566.084 513.181 566.084C518.806 566.084 523.588 565.325 527.525 563.806C531.519 562.288 534.584 560.178 536.722 557.478C538.859 554.778 539.956 551.684 540.013 548.197C539.956 544.934 538.944 542.15 536.975 539.844C535.006 537.481 531.969 535.456 527.863 533.769C523.812 532.025 518.638 530.422 512.338 528.959L494.281 524.741C479.319 521.309 467.534 515.769 458.928 508.119C450.322 500.413 446.047 490.006 446.103 476.9C446.047 466.213 448.916 456.847 454.709 448.803C460.503 440.759 468.519 434.488 478.756 429.988C488.994 425.488 500.666 423.238 513.772 423.238C527.159 423.238 538.775 425.516 548.619 430.072C558.519 434.572 566.197 440.9 571.653 449.056C577.109 457.213 579.894 466.662 580.006 477.406H540.013Z" fill="#07463C"/>
"""

func render(_ size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Apple's grid: an 824 plate on a 1024 canvas with a 185.4 continuous corner.
    // No shadow or edge highlight: both blend into a grey border around the plate.
    // Whole pixels only, or the straight edges blur into a pale rim at 16 to 128 px.
    let inset = (size * 100 / 1024).rounded(.down)
    let box = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: inset, dy: inset)
    let plate = RoundedRectangle(cornerRadius: size * 185.4 / 1024, style: .continuous).path(in: box)
    NSGradient(starting: bright, ending: deep)!.draw(in: NSBezierPath(cgPath: plate.cgPath), angle: -90)

    // At 16 px the sign is a smudge, so the coin stays plain.
    let svg = """
    <svg width="1024" height="1024" viewBox="0 0 1024 1024" fill="none" xmlns="http://www.w3.org/2000/svg">
    \(coinAndArrows)\(size > 16 ? dollar : "")</svg>
    """
    NSImage(data: Data(svg.utf8))!.draw(in: NSRect(x: 0, y: 0, width: size, height: size))

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("CurrencyPop.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = render(CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try data.write(to: iconset.appendingPathComponent(name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path,
                      "-o", root.appendingPathComponent("CurrencyPop.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)

print(iconutil.terminationStatus == 0 ? "wrote CurrencyPop.icns" : "iconutil failed")
exit(iconutil.terminationStatus)

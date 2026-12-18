import SwiftUI

enum Palette {
    private static func tone(_ day:Int,_ night:Int)->Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let hex=appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? night : day
            return NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,
                           blue:CGFloat(hex&255)/255,alpha:1)
        })
    }
    static let paper=tone(0xffffff,0x212121)
    static let surface=paper
    static let sidebar=tone(0xf7f7f7,0x181818)
    static let backdrop=tone(0xf2f2f2,0x151515)
    static let wash=tone(0xeaeaea,0x303030)
    static let hover=tone(0xf0f0f0,0x292929)
    static let ink=tone(0x202020,0xf1f1f1)
    static let quiet=tone(0x696969,0xababab)
    static let accent=tone(0x191919,0xf3f3f3)
    static let reverse=tone(0xffffff,0x171717)
    static let edge=tone(0xe6e6e6,0x393939)
    static let highlight=tone(0x1571bd,0x7ec6ff)
    static let highlightFill=tone(0xe6f2fd,0x24394b)
    static let syntax=tone(0x166c60,0x89d5c5)
}

struct PrimaryAction:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium)).foregroundStyle(Palette.reverse)
            .padding(.horizontal,16).frame(height:33)
            .background(Palette.accent,in:Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.77:1):0.38)
            .contentShape(Capsule())
    }
}

struct SecondaryAction:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium)).foregroundStyle(Palette.ink)
            .padding(.horizontal,15).frame(height:33)
            .background(configuration.isPressed ? Palette.wash:Palette.paper,in:Capsule())
            .overlay(Capsule().stroke(Palette.edge,lineWidth:1))
            .contentShape(Capsule())
    }
}

struct BrandMark:View {
    @Environment(\.colorScheme) private var scheme
    let size:CGFloat
    private static let source: NSImage = {
        guard let url=Bundle.main.url(forResource:"SodaraMark",withExtension:"png"),
              let image=NSImage(contentsOf:url) else {return NSApp.applicationIconImage}
        return image
    }()
    var body:some View {
        Image(nsImage:Self.source).resizable()
            .renderingMode(scheme == .dark ? .template:.original)
            .interpolation(.high).scaledToFit().foregroundStyle(Palette.ink)
            .frame(width:size,height:size)
    }
}

enum MenuBarMark {
    // Use the status bar's appearance, which can differ from the app window.
    static let image: NSImage = {
        let mark = NSImage(named:"SodaraMenuTemplate")
            ?? NSImage(named:"SodaraMark")
            ?? NSApp.applicationIconImage!
        let icon = mark.copy() as! NSImage
        icon.size = NSSize(width:18,height:18)
        icon.isTemplate = true
        icon.accessibilityDescription = "Sodara"
        return icon
    }()
}

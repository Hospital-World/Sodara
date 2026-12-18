import SwiftUI

struct ExtractionProgress:View {
    enum Layout { case firstPage, toolbar, queue }
    let layout:Layout
    let status:String
    let processed:Int
    let total:Int
    let running:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction:Double {min(1,max(0,Double(processed)/Double(max(1,total))))}
    private var label:String {running ? status : "等待提取"}
    private var count:String {"\(processed) / \(total) 页"}
    private var tint:Color {Palette.syntax}

    var body:some View {
        Group {
            if !running {
                Label(label,systemImage:"clock").foregroundStyle(Palette.quiet)
            } else if layout == .toolbar {
                HStack(spacing:16) {
                    Text(label).fontWeight(.medium)
                    track
                    if total>1 {
                        Text("已处理 "+count).foregroundStyle(Palette.quiet)
                        Text(fraction,format:.percent.precision(.fractionLength(0))).fontWeight(.semibold)
                    }
                }
            } else {
                VStack(spacing:layout == .queue ? 7:12) {
                    HStack {
                        Text(label).fontWeight(.medium)
                        Spacer(minLength:4)
                        if total>1 {
                            Text(layout == .queue ? fraction.formatted(.percent.precision(.fractionLength(0))) : "共 \(total) 页")
                                .foregroundStyle(Palette.quiet)
                        }
                    }
                    track
                }
            }
        }
        .font(.system(size:layout == .queue ? 12:13)).monospacedDigit().lineLimit(1)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(running && total>1 ? "已处理 "+count:""))
    }

    private var track:some View {
        GeometryReader { proxy in
            let width=proxy.size.width
            ZStack(alignment:.leading) {
                Capsule().fill(Palette.wash)
                if processed==0 {
                    // The engine reports whole pages only. Never simulate a completion percentage.
                    Sweep(paused:reduceMotion) { position in
                        Capsule().fill(LinearGradient(colors:[tint.opacity(0.15),tint,tint.opacity(0.15)],startPoint:.leading,endPoint:.trailing))
                            .frame(width:width*0.38)
                            .offset(x:position*width*0.62)
                    }
                } else {
                    Capsule().fill(LinearGradient(colors:[tint,tint.opacity(0.76)],startPoint:.leading,endPoint:.trailing))
                        .frame(width:width*fraction)
                        .animation(reduceMotion ? nil:.easeOut(duration:0.28),value:fraction)
                }
            }.clipShape(Capsule())
        }.frame(height:layout == .queue ? 3:5)
    }
}

struct ScanningDocument:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        ZStack {
            RoundedRectangle(cornerRadius:8).fill(Palette.wash).rotationEffect(.degrees(-10)).offset(x:-4,y:1)
            RoundedRectangle(cornerRadius:8).fill(Palette.paper)
                .overlay(RoundedRectangle(cornerRadius:8).stroke(Palette.edge))
                .shadow(color:.black.opacity(0.06),radius:5,y:3)
            VStack(alignment:.leading,spacing:6) {
                ForEach(0..<5,id:\.self) { index in
                    Capsule().fill(index==0 ? Palette.quiet:Palette.edge)
                        .frame(width:index==0 ? 17:index==4 ? 21:30,height:2.5)
                }
            }
            let beam=Capsule().fill(Palette.syntax).frame(width:62,height:2)
                .shadow(color:Palette.syntax.opacity(0.28),radius:4)
            Sweep(paused:reduceMotion) { position in
                beam.offset(y:44*position-22)
            }
        }.frame(width:48,height:62).accessibilityHidden(true)
    }
}

private struct Sweep<Content:View>:View {
    let paused:Bool
    @ViewBuilder let content:(CGFloat)->Content

    var body:some View {
        if paused {content(0.5)}
        else {
            TimelineView(.animation(minimumInterval:1.0/30)) { timeline in
                let elapsed=timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:3)
                content(0.5-0.5*cos(elapsed*2*Double.pi/3))
            }
        }
    }
}

// Only the active document runs a clock. Finished jobs retain their accumulated duration.
struct ExtractionTime {
    private var intervals=[ClosedRange<TimeInterval>]()
    private(set) var elapsed:TimeInterval=0
    private(set) var started:TimeInterval?
    mutating func start(at now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        if started==nil {started=now}
    }
    mutating func stop(at now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        if let start=started {intervals.append(start...max(start,now))}
        elapsed=value(at:now)
        started=nil
    }
    func value(at now:TimeInterval=ProcessInfo.processInfo.systemUptime)->TimeInterval {
        elapsed + (started.map{max(0,now-$0)} ?? 0)
    }
    static func total(_ jobs:[Job])->Self {
        var result=Self()
        // Count overlapping work once, while excluding idle gaps and review time.
        var ranges=jobs.flatMap{$0.timing.intervals}
        if let active=jobs.compactMap({$0.timing.started}).min() {
            ranges.append(active...TimeInterval.infinity)
        }
        for range in ranges.sorted(by:{$0.lowerBound<$1.lowerBound}) {
            if let previous=result.intervals.last,previous.upperBound>=range.lowerBound {
                result.intervals.removeLast()
                result.intervals.append(previous.lowerBound...max(previous.upperBound,range.upperBound))
            } else {result.intervals.append(range)}
        }
        if let last=result.intervals.last,last.upperBound.isInfinite {
            result.started=last.lowerBound
            result.intervals.removeLast()
        }
        result.elapsed=result.intervals.reduce(0){$0+($1.upperBound-$1.lowerBound)}
        return result
    }
    static func display(_ seconds:TimeInterval)->String {
        if seconds<0.1 {return "<0.1 秒"}
        let tenths=Int((seconds*10).rounded())
        if tenths<600 {return "\(tenths/10).\(tenths%10) 秒"}
        let whole=tenths/10
        if whole<3600 {return "\(whole/60) 分 \(whole%60) 秒"}
        return "\(whole/3600) 小时 \(whole/60%60) 分 \(whole%60) 秒"
    }
}

struct ElapsedLabel:View {
    let timing:ExtractionTime
    var compact=false
    var body:some View {
        Group {
            if timing.started != nil {
                TimelineView(.periodic(from:.now,by:0.5)) {_ in label(timing.value())}
            } else if timing.elapsed>0 {label(timing.elapsed)}
        }.monospacedDigit().foregroundStyle(Palette.quiet).lineLimit(1)
            .help("累计提取耗时，包含重试，不含排队、选页和校对时间。")
    }
    private func label(_ duration:TimeInterval)->some View {
        let text=ExtractionTime.display(duration)
        return HStack(spacing:5) {
            Image(systemName:"clock").accessibilityHidden(true)
            Text(compact ? text:"提取耗时 "+text)
        }.fixedSize().accessibilityElement(children:.ignore).accessibilityLabel("提取耗时 "+text)
    }
}

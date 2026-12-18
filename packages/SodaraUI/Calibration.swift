import SwiftUI
import CoreText
import Darwin

struct SpeedProfile:Codable {
    let key:String
    let date:Date
    let rates:[Double] // Pages per minute at 1, 2, ... simultaneous lanes.
    var lanes:Int {
        guard let peak=rates.max(),let index=rates.firstIndex(where:{$0>=peak*0.9}) else {return 1}
        return index+1
    }
    private static let host:String = {
        var bytes=[CChar](repeating:0,count:256),size=256
        let model=sysctlbyname("hw.model",&bytes,&size,nil,0)==0 ? String(cString:bytes):"unknown"
        let system=ProcessInfo.processInfo
        return "\(model)-\(system.physicalMemory)-\(system.processorCount)-\(ProcessingCapacity.local.cores)-\(system.operatingSystemVersion.majorVersion)"
    }()
    static func signature(_ pack:Pack,cpu:Bool)->String {
        let backend=pack == .enhanced && !cpu ? "metal":"cpu"
        let artifacts=pack.files.map{$0.sha256}.joined(separator:"-")
        return "v1-\(host)-\(backend)-\(Pack.small.version)-\(artifacts)"
    }
    static let storage="localOCRCalibration"
    static func read()->[String:SpeedProfile] {
        guard let data=UserDefaults.standard.data(forKey:storage) else {return [:]}
        return (try? PropertyListDecoder().decode([String:SpeedProfile].self,from:data)) ?? [:]
    }
}

enum OCRCalibration {
    static var canRun:Bool {
        let p=ProcessInfo.processInfo
        return !p.isLowPowerModeEnabled && p.thermalState.rawValue<ProcessInfo.ThermalState.serious.rawValue &&
            ProcessingCapacity.read("kern.memorystatus_vm_pressure_level")<4
    }

    // Synthesized in memory. Never sample a user's files, queue or clipboard.
    static func sample(table:Bool) throws -> Data {
        let ctx=try Input.context(960,1200)
        let lines=table ? [
            "Sodara   ·   物品清单   2026",
            "编号           名称               数量             单价",
            "A 102          记录本             25               12.80",
            "B 206          订书机             36               20.50",
            "C 317          文件夹             18               10.00",
            "D 415          水彩笔             42               24.60",
            "E 512          标签纸             20               16.80",
            "F 630          铅笔盒             30               13.20"
        ]:[
            "Sodara   ·   本机性能测试",
            "清晨的阳光落在窗边，书桌上的笔记本翻开了新的一页。",
            "这份示例文档用于测量多页文字识别的处理速度。",
            "Local document recognition   2026.12",
            "目录中的每份文件都应保留原有页码与阅读顺序。",
            "文档编号 A-1024     数量 36     记录值 128.50",
            "第二章   图文整理",
            "整理资料时，先核对标题，再检查每段文字和数字。"
        ]
        for (i,line) in lines.enumerated() {
            let font=CTFontCreateWithName("PingFangSC-Regular" as CFString,i==0 ? 40:29,nil)
            let string=NSAttributedString(string:line,attributes:[
                NSAttributedString.Key(kCTFontAttributeName as String):font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0,alpha:1)])
            ctx.textPosition=CGPoint(x:60,y:1070-i*106)
            CTLineDraw(CTLineCreateWithAttributedString(string),ctx)
        }
        guard let image=ctx.makeImage(),
              let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {
            throw Issue("无法生成测速样本。")
        }
        return data
    }

    // Each lane gets a separate worker, as in the live scheduler. Cancellation
    // terminates an in-flight read instead of waiting for the current model.
    static func lane(_ pack:Pack,_ cpu:Bool,_ pages:[Data]) async throws -> [String] {
        let session=Extraction()
        let watchdog=DispatchWorkItem {session.stop()}
        DispatchQueue.global().asyncAfter(deadline:.now()+120,execute:watchdog)
        defer {watchdog.cancel();session.stop()}
        return try await withTaskCancellationHandler {
            var output=[String]()
            for bytes in pages {
                try Task.checkCancellation()
                let value=try autoreleasepool { () throws -> String in
                    let request=Request(id:UUID(),pages:[1],model:pack,force:true)
                    let page=try session.process(1,source:Input.open(bytes,ext:"png"),request:request,cpu:cpu)
                    guard page.error==nil,!page.method.contains("回退"),page.text.count>=16 else {
                        throw Issue("样本未能由指定模型完整识别。")
                    }
                    return page.text
                }
                output.append(value)
            }
            return output
        } onCancel:{session.stop()}
    }

    static func measure(_ pack:Pack,cpu:Bool,limit:Int,
                        update:@escaping @MainActor (Int)->Void) async throws -> SpeedProfile {
        let pages=try [sample(table:false),sample(table:true)]
        var rates=[Double]()
        // Warm up the local runtime, especially Metal shader compilation.
        _=try await lane(pack,cpu,[pages[0]])
        var reference=[String]()
        for count in 1...limit {
            try Task.checkCancellation()
            guard canRun else {throw Issue("系统负载较高或正在使用低电量模式。")}
            await update(count)
            let start=ProcessInfo.processInfo.systemUptime
            let results=try await withThrowingTaskGroup(of:[String].self) {group in
                for _ in 0..<count {
                    group.addTask {try await lane(pack,cpu,pages)}
                }
                var values=[[String]]()
                for try await value in group {values.append(value)}
                return values
            }
            let seconds=ProcessInfo.processInfo.systemUptime-start
            try Task.checkCancellation()
            guard canRun,seconds>0,seconds.isFinite else {throw Issue("测速条件发生变化。")}
            if count==1 {reference=results[0]}
            // Discard this and higher levels on an output mismatch.
            guard results.allSatisfy({$0==reference}) else {break}
            rates.append(60*Double(count*pages.count)/seconds)
        }
        guard !rates.isEmpty else {throw Issue("无有效测速结果。")}
        return SpeedProfile(key:SpeedProfile.signature(pack,cpu:cpu),date:Date(),rates:rates)
    }
}

extension Workspace {
    func profile(_ pack:Pack)->SpeedProfile? {
        guard let result=speedProfiles[pack.rawValue],
              result.key==SpeedProfile.signature(pack,cpu:cpu),
              !result.rates.isEmpty,result.rates.allSatisfy({$0.isFinite && $0>0}) else {return nil}
        return result
    }
    var installedPacks:[Pack] {
        Pack.allCases.filter{installed.contains($0)}
    }
    private var calibrationIdle:Bool {
        taskCount==0 && operation==nil && !calibrationRunning
    }

    func scheduleCalibration(after seconds:Int=4) {
        guard calibrationEnabled,calibrationIdle,calibrationDelay==nil,
              installedPacks.contains(where:{profile($0)==nil && !calibrationSkipped.contains($0)}) else {return}
        calibrationDelay=Task { [weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            guard !Task.isCancelled,let self else {return}
            self.calibrationDelay=nil
            self.startCalibration(manual:false)
        }
    }

    func stopCalibration(user:Bool=false) {
        calibrationDelay?.cancel();calibrationDelay=nil
        guard calibrationRunning else {return}
        calibrationGeneration=UUID()
        calibrationTask?.cancel();calibrationTask=nil
        calibrationRunning=false
        if user {
            calibrationSkipped.formUnion(installedPacks)
            calibrationStatus="已取消，保留完成的测速结果。"
        } else {
            calibrationStatus="测速已让出资源，未校准的模型将在空闲时继续。"
        }
    }

    func startCalibration(manual:Bool) {
        guard calibrationIdle else {return}
        calibrationDelay?.cancel();calibrationDelay=nil
        if manual {calibrationSkipped.removeAll()}
        let packs=installedPacks.filter{manual || (profile($0)==nil && !calibrationSkipped.contains($0))}
        guard !packs.isEmpty else {return}
        guard OCRCalibration.canRun else {
            calibrationStatus="低电量模式、过热或内存压力过高时暂缓测速。"
            scheduleCalibration(after:45)
            return
        }
        let token=UUID(),cpuMode=cpu
        calibrationGeneration=token
        calibrationRunning=true
        calibrationStatus="正在准备本机测速…"
        calibrationTask=Task {
            var failed=[String]()
            for pack in packs {
                guard token==calibrationGeneration,!Task.isCancelled else {return}
                let maxLanes=capacity.limit(pack,mode:.custom,requested:capacity.maximum,cpu:cpuMode)
                calibrationStatus="\(pack.label) · 正在预热"
                do {
                    let result=try await OCRCalibration.measure(pack,cpu:cpuMode,limit:maxLanes) { [weak self] count in
                        guard let self,self.calibrationGeneration==token else {return}
                        self.calibrationStatus="\(pack.label) · 测试 \(count) / \(maxLanes) 路"
                    }
                    guard token==calibrationGeneration,!Task.isCancelled else {return}
                    var next=speedProfiles
                    next[pack.rawValue]=result
                    let data=try PropertyListEncoder().encode(next)
                    UserDefaults.standard.set(data,forKey:SpeedProfile.storage)
                    speedProfiles=next
                } catch {
                    guard token==calibrationGeneration,!Task.isCancelled else {return}
                    if !OCRCalibration.canRun {
                        calibrationRunning=false;calibrationTask=nil
                        calibrationStatus="系统资源受限，未校准的模型稍后继续。"
                        scheduleCalibration(after:45)
                        return
                    }
                    calibrationSkipped.insert(pack)
                    failed.append(pack.label)
                }
            }
            calibrationRunning=false;calibrationTask=nil
            calibrationStatus=failed.isEmpty ? "测速完成，智能调节将使用本机结果。":
                failed.joined(separator:"、")+" 测速未完成，保留原设置。"
            if manual {notify(calibrationStatus)}
        }
    }
}

struct CalibrationControls:View {
    @EnvironmentObject private var store:Workspace
    var body:some View {
        LabeledContent("本机测速") {
            if store.calibrationRunning {
                ProgressView().controlSize(.small)
                Button("取消测速"){store.stopCalibration(user:true)}
            } else {
                Button("重新测速"){store.startCalibration(manual:true)}
                    .disabled(store.taskCount>0 || store.operation != nil)
            }
        }
        VStack(alignment:.leading,spacing:7) {
            if !store.calibrationStatus.isEmpty {
                Text(store.calibrationStatus).foregroundStyle(Palette.ink)
            }
            ForEach(store.installedPacks) { pack in
                HStack {
                    Text(pack.label)
                    Spacer()
                    if let result=store.profile(pack) {
                        Text(result.date,format:.dateTime.month().day().hour().minute())
                        Text("推荐 \(result.lanes) 路").foregroundStyle(Palette.ink)
                            .help(result.rates.enumerated().map{ "\($0.offset+1) 路 · "+String(format:"%.1f",$0.element)+" 页/分" }.joined(separator:"\n"))
                    } else {Text("未校准 · 使用硬件建议")}
                }.monospacedDigit()
            }
            Text("使用本机生成的样本测试已安装模型。结果仅用于智能调节，提取文档时优先处理你的任务。")
                .fixedSize(horizontal:false,vertical:true)
        }.font(.callout).foregroundStyle(Palette.quiet)
    }
}

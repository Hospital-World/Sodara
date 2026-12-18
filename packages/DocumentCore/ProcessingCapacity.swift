import Foundation
import Darwin

enum ProcessingMode:String,CaseIterable {
    case smart, eco, fast, custom
    var title:String {
        switch self {
        case .smart:return "智能调节"
        case .eco:return "节能模式"
        case .fast:return "高性能模式"
        case .custom:return "自定义"
        }
    }
    var detail:String {
        switch self {
        case .smart:return "根据本机性能、识别模型和系统负载自动调整。"
        case .eco:return "每次只处理一页，减少资源占用。"
        case .fast:return "优先批量吞吐，处理时可能增加温度和内存占用。"
        case .custom:return "文件夹和多页文档共用此上限，系统压力大时自动降低。"
        }
    }
}

struct ProcessingCapacity {
    let cores:Int, memory:Int
    static func read(_ key:String)->Int {
        var value:Int32=0
        var size=MemoryLayout<Int32>.size
        return sysctlbyname(key,&value,&size,nil,0)==0 ? Int(value):0
    }
    static let local=Self(cores:read("hw.perflevel0.physicalcpu"),
                          memory:Int(ProcessInfo.processInfo.physicalMemory >> 30))
    var maximum:Int {
        guard cores>=3,memory>=12 else {return 1}
        return min(6,cores+1,memory/3)
    }

    // Values are total page slots, not the number of ONNX threads.
    func limit(_ pack:Pack, mode:ProcessingMode, requested:Int, cpu:Bool)->Int {
        let ceiling:Int
        switch pack {
        case .enhanced:ceiling=cpu || memory<18 || cores<5 ? 1:2
        case .medium:ceiling=memory<16 ? 1:3
        case .small:ceiling=4
        case .tiny:ceiling=6
        }
        let cap=min(maximum,ceiling)
        let standard:Int
        switch pack {
        case .enhanced:standard=1
        case .medium:standard=memory>=18 && cores>=5 ? 2:1
        case .small:standard=memory>=36 && cores>=8 ? 3:(memory>=16 && cores>=4 ? 2:1)
        case .tiny:standard=memory>=36 && cores>=8 ? 4:(memory>=18 && cores>=5 ? 3:2)
        }
        switch mode {
        case .smart:return min(cap,standard)
        case .eco:return 1
        case .fast:return min(cap,standard+1,pack == .small && cores<=5 ? 2:cap,
                              pack == .tiny && cores<=5 ? 3:cap)
        case .custom:return min(cap,max(1,requested))
        }
    }
}

struct ProcessingLoad {
    private var previousSwap:UInt64?
    private var reducedUntil:TimeInterval=0
    private var singleUntil:TimeInterval=0
    private var lastSample:TimeInterval = -1
    private var lowPower=false

    mutating func sample() {
        let system=ProcessInfo.processInfo
        let now=system.systemUptime
        guard now-lastSample>=1 else {return}
        lastSample=now
        lowPower=system.isLowPowerModeEnabled
        let pressure=ProcessingCapacity.read("kern.memorystatus_vm_pressure_level")
        var swap=xsw_usage()
        var size=MemoryLayout<xsw_usage>.size
        var growth=false
        if sysctlbyname("vm.swapusage",&swap,&size,nil,0)==0 {
            let used=UInt64(swap.xsu_used)
            if let before=previousSwap {growth=used>before+128*1024*1024}
            previousSwap=used
        }
        observe(now:now,pressure:pressure,thermal:system.thermalState,swapping:growth)
    }

    mutating func observe(now:TimeInterval,pressure:Int,thermal:ProcessInfo.ThermalState,swapping:Bool) {
        if pressure>=4 || thermal.rawValue>=ProcessInfo.ThermalState.serious.rawValue {
            singleUntil=now+20
            reducedUntil=now+35
        } else if thermal == .fair || (pressure>=2 && swapping) {
            reducedUntil=now+15
        }
    }

    func adjusted(_ base:Int,mode:ProcessingMode,now:TimeInterval=ProcessInfo.processInfo.systemUptime)->Int {
        if now<singleUntil || (mode == .smart && lowPower) {return 1}
        if now<reducedUntil {return max(1,base-1)}
        return base
    }
}

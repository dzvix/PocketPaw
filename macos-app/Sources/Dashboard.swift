import SwiftUI

private let coffee = Color(red: 0.20, green: 0.145, blue: 0.11)
private let clay = Color(red: 0.79, green: 0.28, blue: 0.105)
private let sand = Color(red: 0.98, green: 0.957, blue: 0.92)
private let moss = Color(red: 0.13, green: 0.39, blue: 0.29)

struct Portrait: View {
    var photo: NSImage?
    var pose = "curious"
    var size: CGFloat
    var body: some View {
        Group {
            if let image = photo ?? NSImage(named: pose) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else { Image(systemName: "pawprint.fill").resizable().scaledToFit() }
        }
        .frame(width: size * 1.42, height: size * 1.68)
        .offset(x: photo == nil ? -size * 0.203 : 0, y: size * 0.21)
        .frame(width: size, height: size).clipped()
    }
}

private struct FogSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? moss : coffee.opacity(0.25))
                .frame(width: 38, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(3)
                }
                .animation(.easeOut(duration: 0.16), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("桌面渐变模糊")
        .accessibilityValue(configuration.isOn ? "开" : "关")
    }
}

private struct Selection: View {
    let label: String, symbol: String
    let values: [Int], titles: [String]
    @Binding var choice: Int
    var body: some View {
        HStack {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(clay)
            Text(label).fontWeight(.medium)
            Spacer()
            HStack(spacing: 2) {
                ForEach(values.indices, id: \.self) { i in
                    let selected = choice == values[i]
                    Button { choice = values[i] } label: {
                        Text(titles[i]).font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 25)
                            .background(selected ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .shadow(color: coffee.opacity(selected ? 0.08 : 0), radius: 2, y: 1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(selected ? clay : coffee.opacity(0.7))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(3).frame(width: 218).background(sand, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

struct Dashboard: View {
    static let size = CGSize(width: 436, height: 586)
    @ObservedObject var model: Supervisor
    private var headline: String {
        switch model.mode {
        case .off: return "今天我监工！"
        case .preview: return "抓到你啦！"
        case .stopping: return "正在下岗…"
        case .paused: return "休息一会儿"
        case .authorizing: return "等待相机授权"
        case .denied: return "相机未授权"
        case .failed: return "没连上相机"
        case .running:
            let p = model.posture
            if !p.available { return "看向镜头吧" }
            if !p.ready { return "坐直，保持两秒" }
            return p.issue?.rawValue ?? "坐得很棒！"
        }
    }
    private var detail: String {
        switch model.mode {
        case .off: return "坐直看向镜头，让我记住\n你的日常坐姿。"
        case .preview: return "正在演示靠得太近时的提醒。"
        case .stopping: return "正在关闭相机，请稍候。"
        case .paused: return "相机已关闭，回来再校准。"
        case .authorizing: return "请在系统弹窗中允许访问。"
        case .denied: return "在系统设置中允许相机访问，\n然后重新开启。"
        case .failed(let why): return why
        case .running:
            let p = model.posture
            if !p.available { return "请单人正对镜头。看不到你时\n不提醒，也不计分。" }
            if !p.ready { return "保持头部稳定，正在校准…" }
            if let issue = p.issue { return p.alert ? issue.message : "回到刚才的坐姿就好。" }
            return "低头、歪头或离屏幕太近，\n我就出来提醒你。"
        }
    }
    private var buttonText: String {
        if model.stopping { return "关闭相机中" }
        if model.previewing { return "结束预览" }
        if model.active { return "暂停监工" }
        return model.mode == .paused ? "重新上岗" : "开启监工"
    }
    private var hero: some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.81), Color(red: 1, green: 0.80, blue: 0.59)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.41)).frame(width: 206, height: 206).offset(x: 4, y: 49)
            Portrait(photo: model.customPhoto, pose: model.posture.ready && model.posture.issue == nil ? "happy" : "curious",
                     size: 181).offset(x: -9, y: 6)
            Image(systemName: "sparkles").font(.system(size: 24, weight: .medium)).foregroundStyle(.white)
                .offset(x: -166, y: -106)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "pawprint.fill")
                    Text("\(model.name)  /  坐姿监工  2.0")
                }.font(.system(size: 12, weight: .semibold)).foregroundStyle(clay)
                Text(headline).font(.system(size: 27, weight: .heavy, design: .rounded))
                Text(detail).font(.system(size: 13)).foregroundStyle(coffee.opacity(0.78)).lineSpacing(3)
                    .frame(width: 211, height: 39, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
                if model.mode == .running {
                    ProgressView(value: model.posture.ready && model.posture.issue == nil && model.posture.available
                                 ? 1 : model.posture.progress)
                        .tint(model.posture.issue == nil ? moss : clay).frame(width: 166)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 27).padding(.top, 47)
        }.frame(width: Self.size.width, height: 182).clipped()
    }

    private func stat(_ value: String, _ name: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).monospacedDigit()
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(coffee.opacity(0.65))
        }.frame(maxWidth: .infinity)
    }

    var body: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 14) {
                HStack(spacing: 0) {
                    stat(model.stats.score.map { "\($0)%" } ?? "—", "今日坐姿达标")
                        .foregroundStyle(moss)
                        .help("有效监测时间中，未触发持续偏离提醒的时间占比")
                    Divider().frame(height: 29)
                    stat(String(format: "%02d:%02d", Int(model.stats.total)/60, Int(model.stats.total)%60), "监测时长")
                    Divider().frame(height: 29)
                    stat("\(model.stats.warnings)", "提醒次数")
                }.frame(height: 65)
                VStack(spacing: 12) {
                    Selection(label: "偏离多久提醒", symbol: "timer", values: [1,3,5,10], titles: ["1 秒","3 秒","5 秒","10 秒"], choice: $model.delay)
                    Selection(label: "灵敏度", symbol: "scope", values: [0,1,2], titles: ["宽松","标准","严格"], choice: $model.sensitivity)
                    Selection(label: model.muted ? "总静音中" : "提醒声音", symbol: "speaker.wave.2", values: [0,1,2], titles: ["安静","铃声","语音"], choice: $model.audio)
                        .disabled(model.muted)
                    Divider()
                    HStack {
                        Image(systemName: "rectangle.on.rectangle").frame(width: 20).foregroundStyle(clay)
                        Text("桌面渐变模糊").fontWeight(.medium)
                        Spacer()
                        Text("最长 7 秒").font(.caption).foregroundStyle(coffee.opacity(0.55))
                        Toggle("桌面渐变模糊", isOn: $model.fog).labelsHidden().toggleStyle(FogSwitch())
                    }
                }.padding(16).background(.white, in: RoundedRectangle(cornerRadius: 18))
                HStack(spacing: 10) {
                    Button {
                        if model.active || model.previewing { model.stop(model.active ? .paused : .off) }
                        else { model.start() }
                    } label: {
                        Label(buttonText, systemImage: model.previewing || model.active ? "pause.fill" : "video.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(.white)
                            .background(model.active ? moss : clay, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button {
                        if model.mode == .denied {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        } else if model.active { model.calibrate() }
                        else { model.preview() }
                    } label: {
                        Text(model.mode == .denied ? "相机设置" : model.active ? "重新校准" : "预览提醒")
                            .fontWeight(.semibold).frame(width: 123, height: 46)
                            .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    }.disabled(model.previewing || model.mode == .authorizing)
                }.buttonStyle(.plain).disabled(model.stopping)
                Label(model.active ? "关窗继续监工 · 点菜单栏爪印可暂停" : "相机仅在监工时开启 · 本机识别，不录像",
                      systemImage: model.active ? "pawprint.fill" : "lock.fill")
                    .font(.system(size: 11.5)).foregroundStyle(coffee.opacity(0.68))
            }.padding(.horizontal, 21).padding(.top, 8)
            Spacer(minLength: 0)
        }.font(.system(size: 13)).foregroundStyle(coffee)
            .frame(width: Self.size.width, height: Self.size.height).background(sand)
            .environment(\.colorScheme, .light).ignoresSafeArea()
    }
}

struct WarningView: View {
    let issue: Issue, demo: Bool, photo: NSImage?
    let pause: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Portrait(photo: photo, pose: "idle", size: 230)
            VStack(spacing: 10) {
                Text(demo ? "提醒预览  ·  相机未开启" : "坐姿监工  ·  \(issue.rawValue)")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(clay)
                Text(issue.message).font(.system(size: 23, weight: .heavy)).foregroundStyle(coffee)
                Button(action: pause) {
                    Text(demo ? "结束预览" : "暂停监工").font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 18).padding(.vertical, 8).foregroundStyle(.white).background(coffee, in: Capsule())
                }.buttonStyle(.plain)
            }.frame(width: 324, height: 142).background(sand, in: RoundedRectangle(cornerRadius: 28))
        }.frame(width: 344, height: 386).shadow(color: coffee.opacity(0.13), radius: 6, y: 3)
    }
}

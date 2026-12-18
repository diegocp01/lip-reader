import SwiftUI
import AppKit

let violet = Color(red: 0.39, green: 0.265, blue: 0.925)
let ink = Color(red: 0.095, green: 0.08, blue: 0.19)
let lavender = Color(red: 0.70, green: 0.65, blue: 1)

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main struct Hush: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var session = Session()
    var body: some Scene {
        Window("Hush", id: "dictation") {
            Dashboard(s: session)
                .environment(\.locale, Locale(identifier: "en_US"))
                .tint(violet)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 976, height: 604)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

struct LipArt: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red:0.255,green:0.21,blue:0.45), ink],
                           center: .center, startRadius: 0, endRadius: 280)
            Canvas { context, size in
                let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                context.translateBy(x: mid.x, y: mid.y)
                let scale = min(size.width / 475, size.height / 335)
                context.scaleBy(x: scale, y: scale)
                for i in -11...11 {
                    for j in -8...8 {
                        let dot = Path(ellipseIn: CGRect(x: i*18, y: j*18, width: 1, height: 1))
                        context.fill(dot, with: .color(.white.opacity(0.17)))
                    }
                }
                func point(_ u: Double, _ v: Double, _ top: Bool) -> CGPoint {
                    let f = 1 - u*u
                    let seam = (5*cos(u*6)-2)*f - 2
                    let a = abs(u)
                    let cupid = 49 + 11*exp(-pow(a-0.23,2)/0.022) - 15*a
                    let y = top ? seam-f*(6+v*cupid) : seam+f*(7+v*(47+6*a))
                    return CGPoint(x: 136*u + sin(v*Double.pi)*u*f*11, y: y)
                }
                for top in [true,false] {
                    for i in 0...24 {
                        let v = Double(i)/24
                        var path = Path()
                        path.move(to: point(-1,v,top))
                        for j in -59...60 { path.addLine(to: point(Double(j)/60,v,top)) }
                        let edge = (i==0 || i==24)
                        context.stroke(path, with: .color((top ? lavender : .cyan).opacity(edge ? 0.92 : 0.34)), lineWidth: edge ? 1.4 : 0.65)
                    }
                    for i in -24...24 {
                        var p = Path()
                        let u = Double(i)/25
                        p.move(to: point(u,0,top))
                        for j in 1...20 { p.addLine(to: point(u,Double(j)/20,top)) }
                        context.stroke(p, with: .color(.white.opacity(0.65)), lineWidth: 0.7)
                    }
                }
            }
        }
    }
}

struct CameraPanel: View {
    @ObservedObject var s: Session
    var dot: Color {
        switch s.phase {
        case .capturing: return Color(red: 1,green: 0.37,blue: 0.4)
        case .ready: return .mint
        case .retry: return .orange
        default: return lavender
        }
    }
    var body: some View {
        ZStack {
            if s.previewing {
                ink
                if !s.checking { Preview(session: s.camera.session) }
            } else { LipArt() }
            GeometryReader { geo in
                let w = geo.size.width * (s.previewing ? 0.25 : 0.17)
                let h = geo.size.height * (s.previewing ? 0.14 : 0.22)
                let bounds = CGRect(origin:.zero,size:geo.size).insetBy(dx:w,dy:h)
                Path(roundedRect: bounds, cornerRadius: 12)
                    .stroke(.white.opacity(0.62), lineWidth: 1.6)
                    .mask {
                        HStack {
                            VStack { Rectangle().frame(width:26,height:26); Spacer(); Rectangle().frame(width:26,height:26) }
                            Spacer()
                            VStack { Rectangle().frame(width:26,height:26); Spacer(); Rectangle().frame(width:26,height:26) }
                        }.padding(.horizontal,w-1).padding(.vertical,h-1)
                    }
            }.allowsHitTesting(false)
            VStack {
                HStack {
                    HStack(spacing: 8) {
                        if [.starting,.reading].contains(s.phase) {
                            ProgressView().controlSize(.small).colorScheme(.dark)
                        } else { Circle().fill(dot).frame(width: 8,height: 8) }
                        Text(s.phase.rawValue)
                        if s.phase == .capturing { Text(String(format: "%.1f s", s.seconds)).monospacedDigit() }
                    }.font(.system(size: 13,weight: .medium)).padding(.horizontal,13).frame(height: 32)
                        .background(.black.opacity(0.4), in: Capsule())
                    Spacer()
                    if s.previewing || s.phase == .starting {
                        Button { s.stop() } label: {
                            Image(systemName: "video.slash").frame(width: 34,height: 34)
                                .background(.black.opacity(0.44),in: Circle())
                        }.buttonStyle(.plain).help("Turn off camera")
                    }
                }
                Spacer()
                HStack(alignment: .bottom) {
                    Label(s.phase == .capturing ? "Mic on" : "Mic off",systemImage:s.phase == .capturing ? "mic.fill" : "mic.slash").font(.system(size: 12, weight: .medium))
                        .padding(.horizontal,10).padding(.vertical,7)
                        .background(.black.opacity(s.previewing ? 0.4 : 0), in: Capsule())
                    Spacer()
                    if let mouth = s.mouth {
                        VStack(spacing: 4) {
                            Image(decorative:mouth,scale:1).resizable().frame(width:90,height:90).clipShape(RoundedRectangle(cornerRadius:9))
                            Text("Video input").font(.caption)
                        }.padding(5).background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius:13))
                    }
                }
            }.padding(16)
        }
        .foregroundStyle(.white)
        .overlay(alignment:.bottomLeading) {
            if s.phase == .capturing {
                GeometryReader { geo in
                    lavender.frame(width:geo.size.width * min(1,s.seconds/10))
                }.frame(height:4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius:21,style:.continuous))
    }
}

struct TranscriptPanel: View {
    @ObservedObject var s: Session
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:9) {
                Image(systemName:"text.alignleft").foregroundStyle(violet)
                Text("Transcript").font(.system(size:18, weight:.semibold))
                Spacer()
                if let take = s.take { Label("\(take.ms) ms", systemImage:"clock").font(.callout).foregroundStyle(.secondary) }
            }
            ZStack(alignment:.topLeading) {
                if s.text.isEmpty {
                    Text("Your words will appear here.").font(.system(size:20)).foregroundStyle(.tertiary)
                        .padding(.leading,5).allowsHitTesting(false)
                }
                TextEditor(text:$s.text).scrollContentBackground(.hidden).font(.system(size:21))
                    .autocorrectionDisabled().disabled(s.busy)
            }.padding(.leading,-5).frame(minHeight:80)
            if let take = s.take, take.raw != s.text, !take.raw.isEmpty {
                VStack(alignment:.leading,spacing:3) {
                    Text("RAW PREDICTION").font(.system(size:10,weight:.semibold)).tracking(0.8)
                    ScrollView { Text(take.raw).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled) }
                        .frame(maxHeight:47)
                }.foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing:17) {
                let count = s.text.split(whereSeparator: { $0.isWhitespace }).count
                Text("\(count) " + (count == 1 ? "word" : "words")).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button { s.text = ""; if !s.testing { s.take = nil } } label: {
                    Label("Clear",systemImage:"trash")
                }.buttonStyle(.plain).disabled(s.text.isEmpty || s.busy)
                Button { s.copy() } label: {
                    Label(s.copied ? "Copied" : "Copy", systemImage:s.copied ? "checkmark" : "square.on.square")
                        .fontWeight(.medium).padding(.horizontal,13).frame(height:34)
                        .foregroundStyle(violet).background(violet.opacity(0.12),in: RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).disabled(s.text.isEmpty || s.busy)
            }
        }
        .padding(22)
        .background(Color(nsColor:.textBackgroundColor),in: RoundedRectangle(cornerRadius:21))
        .overlay(RoundedRectangle(cornerRadius:21).stroke(.primary.opacity(0.08),lineWidth:1))
    }
}

struct ScoreSheet: View {
    @ObservedObject var s: Session
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Test results").font(.title2.bold())
                Spacer()
                Text("\(s.trials.wer) WER  ·  \(s.trials.median) ms median").foregroundStyle(.secondary)
            }
            Table(s.trials) {
                TableColumn("Intended") { Text($0.intended) }
                TableColumn("Raw prediction") { Text($0.take.raw.isEmpty ? "—" : $0.take.raw) }
                TableColumn("WER") { Text([$0].wer) }.width(75)
                TableColumn("Latency") { Text("\($0.take.ms) ms") }.width(80)
            }
            HStack {
                Text("Word error rate uses your original predictions. Lower is better.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { s.results = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:760,height:455)
    }
}

struct Dashboard: View {
    @ObservedObject var s: Session
    @State private var monitor: Any?
    @State private var pointerDown = false
    @State private var confirm = false
    @FocusState private var typingAnswer: Bool

    var header: some View {
        ZStack {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width:41,height:41)
                Text("Hush").font(.system(size:25,weight:.bold)).tracking(-1)
                Spacer()
                Label("English  ·  GPT-6.3 Astra Fast",systemImage:"bolt.fill").font(.callout).foregroundStyle(.secondary)
            }
            Picker("Mode",selection:Binding(get:{ s.testing },set:{ s.changeMode($0) })) {
                Text("Dictate").tag(false)
                Text("Test mode").tag(true)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(width:232).disabled(s.busy)
        }
    }

    var challenge: some View {
        HStack(spacing: 14) {
            VStack(alignment:.leading,spacing:3) {
                Text(s.finished ? "12 TAKES SCORED" : "PHRASE \(s.trials.count+1) OF 12")
                    .font(.system(size:10,weight:.bold)).tracking(1).foregroundStyle(violet)
                Text(s.prompt).font(.title2.weight(.medium))
            }
            Spacer()
            if s.trials.isEmpty {
                Text("10 phrases + pat / bat").foregroundStyle(.secondary)
            } else {
                Button("\(s.trials.wer) WER  ·  \(s.trials.median) ms median  →") { s.results = true }
                    .buttonStyle(.plain).foregroundStyle(violet)
            }
            Button("Reset") { confirm = true }.disabled(s.trials.isEmpty && s.take == nil)
        }.disabled(s.busy)
        .padding(.horizontal,18).padding(.vertical,10).background(.background,in:RoundedRectangle(cornerRadius:14))
        .alert("Discard this test and start over?", isPresented:$confirm) {
            Button("Discard",role:.destructive) { s.reset() }
            Button("Cancel",role:.cancel) {}
        }
    }

    var controls: some View {
        VStack(spacing: 12) {
            if s.finished {
                Button("View results") { s.results = true }.buttonStyle(.borderedProminent).controlSize(.large)
            } else if !s.previewing {
                Button { s.start() } label: {
                    Label(s.phase == .starting ? "Starting…" : "Start camera",systemImage:"video")
                        .frame(width:248,height:54).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(s.busy).modifier(ActionStyle(pressed:false))
            } else {
                HStack(spacing:12) {
                    Image(systemName:"viewfinder").font(.title3)
                    Text(s.phase == .starting ? "Starting…" : s.phase == .reading ? "Reading…" :
                         s.phase == .capturing ? "Release to read" : s.testing && s.take != nil ? "Hold to retry" : "Hold to dictate")
                    Text("Space").font(.system(size:11,weight:.medium)).padding(.horizontal,7).padding(.vertical,3)
                        .overlay(RoundedRectangle(cornerRadius:5).stroke(.white.opacity(0.36)))
                }.frame(width:270,height:54).contentShape(Rectangle())
                .modifier(ActionStyle(pressed:s.phase == .capturing))
                .gesture(DragGesture(minimumDistance:0).onChanged { _ in
                    guard !pointerDown else { return }
                    pointerDown = true
                    if !s.busy { NSApp.keyWindow?.makeFirstResponder(nil); s.begin("pointer") }
                }.onEnded { _ in pointerDown = false; s.release("pointer") })
                .onDisappear { pointerDown = false }
                .accessibilityLabel("Hold Space to dictate")
            }
            if !s.finished {
                Text(s.hint).font(.callout).foregroundStyle(s.phase == .retry ? Color.orange : Color.secondary)
                    .multilineTextAlignment(.center).lineLimit(2).frame(minHeight:18)
            }
        }
    }

    var body: some View {
        VStack(spacing:16) {
            header
            if s.testing { challenge }
            GeometryReader { geo in
                HStack(spacing:16) {
                    CameraPanel(s:s).frame(width: (geo.size.width-16)*0.54, height:geo.size.height)
                    TranscriptPanel(s:s).frame(height:geo.size.height)
                }
            }.frame(minHeight:260)
            if s.testing && s.take != nil && !s.finished {
                HStack(spacing:12) {
                    Text("What did you mouth?").fontWeight(.medium)
                    TextField("Enter the words you intended",text:$s.reference)
                        .autocorrectionDisabled().focused($typingAnswer).onSubmit { s.score(); typingAnswer = false }
                    Button(s.trials.count == 11 ? "Finish test" : "Score & next") { s.score(); typingAnswer = false }
                        .buttonStyle(.borderedProminent).disabled(Trial.tokens(s.reference).isEmpty)
                }.controlSize(.large).disabled(s.busy)
            }
            controls.padding(.top,6)
        }
        .padding(.horizontal,28).padding(.bottom,23).padding(.top,8)
        .frame(minWidth:840,minHeight: s.testing ? 626 : 505)
        .background(LinearGradient(colors:[Color(nsColor:.windowBackgroundColor),violet.opacity(0.05)],
                                   startPoint:.topTrailing,endPoint:.bottomLeading).ignoresSafeArea())
        .sheet(isPresented:$s.results) { ScoreSheet(s:s) }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willResignActiveNotification)) { _ in
            pointerDown = false
            if s.previewing && !s.checking { s.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willMiniaturizeNotification)) { _ in s.stop() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in s.stop() }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; s.stop() }
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp]) { e in
                if e.type == .keyUp && e.keyCode == 49 {
                    s.release("space")
                    return e
                }
                if e.keyCode == 53 && e.type == .keyDown && !s.busy && !s.results && !confirm {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    return nil
                }
                if e.keyCode == 53 && s.busy { if s.phase == .starting { s.stop() } else { s.cancel() }; return nil }
                guard e.keyCode == 49, !s.results, !confirm, s.previewing,
                      e.modifierFlags.intersection([.command,.option,.control]).isEmpty,
                      !(NSApp.keyWindow?.firstResponder is NSTextView) else { return e }
                if e.type == .keyDown { if !e.isARepeat { s.begin("space") } }
                else { s.release("space") }
                return nil
            }
            if CommandLine.arguments.contains("--self-test") { runCheck(s) }
        }
    }
}

struct ActionStyle: ViewModifier {
    let pressed: Bool
    func body(content: Content) -> some View {
        content.font(.system(size:16,weight:.semibold)).foregroundStyle(.white)
            .background((pressed ? Color.indigo : violet).gradient,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.17)))
            .shadow(color:violet.opacity(pressed ? 0.35 : 0.18),radius:8,y:4)
    }
}

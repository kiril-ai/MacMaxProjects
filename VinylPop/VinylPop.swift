import SwiftUI
import AppKit
import Combine

struct Track: Equatable {
    var id = "", title = "Nothing playing", artist = "Press play to open Apple Music", album = ""
    var duration = 0.0
}

@MainActor final class Player: NSObject, ObservableObject {
    @Published var track = Track()
    @Published var art: NSImage?
    @Published var playing = false
    @Published var position = 0.0
    @Published var denied = false

    // Disc angle is derived from time, so pausing freezes it where it is.
    private var baseAngle = 0.0
    private var spinStart: Date?
    func angle(at date: Date) -> Double {
        baseAngle + (spinStart.map { date.timeIntervalSince($0) * 60 } ?? 0)  // 10 rpm, readable
    }
    func setPlaying(_ p: Bool) {
        guard p != playing else { return }
        if p { spinStart = Date() } else { baseAngle = angle(at: Date()); spinStart = nil }
        playing = p
    }

    private var musicRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
    }

    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { denied = (error[NSAppleScript.errorNumber] as? Int) == -1743; return nil }
        denied = false
        return result
    }

    private var ticks = 0

    // Runs every second, mostly without talking to Music: it just advances the progress bar.
    func tick() {
        ticks += 1
        if !musicRunning { if playing || !track.id.isEmpty { clear() } }
        else if ticks % 15 == 0 { refresh() }
        else if playing { position = min(position + 1, track.duration) }
    }

    func clear() { setPlaying(false); track = Track(); art = nil; position = 0 }

    // Music announces play, pause and song changes.
    @objc func musicChanged(_ note: Notification) {
        // Asking a Music that is stopping or quitting could reopen it.
        if note.userInfo?["Player State"] as? String == "Stopped" { clear() } else { refresh() }
    }

    func refresh() {
        guard musicRunning, let r = run("""
        tell application "Music"
            if player state is stopped then return {}
            set t to current track
            return {(database ID of t) as text, name of t, artist of t, album of t, duration of t, player position, (player state is playing)}
        end tell
        """), r.numberOfItems == 7 else {
            clear()
            return
        }
        func s(_ i: Int) -> String { r.atIndex(i)?.stringValue ?? "" }
        func n(_ i: Int) -> Double { r.atIndex(i)?.coerce(toDescriptorType: typeIEEE64BitFloatingPoint)?.doubleValue ?? 0 }
        let new = Track(id: s(1) + s(2) + s(3), title: s(2), artist: s(3), album: s(4), duration: n(5))
        position = n(6)
        setPlaying(r.atIndex(7)?.booleanValue ?? false)
        if new.id != track.id { track = new; art = nil; loadArt(for: new) }
    }

    private func loadArt(for t: Track) {
        if let d = run("tell application \"Music\" to get raw data of artwork 1 of current track")?.data,
           let image = NSImage(data: d) { art = image; return }
        // Streamed songs often have no local artwork: ask Apple's public iTunes search.
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: "\(t.artist) \(t.title)"),
                        .init(name: "entity", value: "song"), .init(name: "limit", value: "1")]
        let url = c.url!
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let link = (json["results"] as? [[String: Any]])?.first?["artworkUrl100"] as? String,
                  let big = URL(string: link.replacingOccurrences(of: "100x100", with: "600x600")),
                  let (bytes, _) = try? await URLSession.shared.data(from: big) else { return }
            if track.id == t.id { art = NSImage(data: bytes) }
        }
    }

    @Published var notice: String?

    func playlists() -> [String] {
        guard let r = run("tell application \"Music\" to get name of (every playlist whose special kind is none)"),
              r.numberOfItems > 0 else { return [] }
        return (1...r.numberOfItems).compactMap { r.atIndex($0)?.stringValue }
            .filter { $0 != "Library" && $0 != "Music" }
    }

    // Also opens Music if it is closed.
    @discardableResult func play(playlist name: String) -> Bool {
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let ok = run("tell application \"Music\" to play playlist \"\(safe)\"") != nil
        notice = ok ? nil : "Couldn't play \"\(name)\". Click the record to pick a playlist."
        refresh()
        return ok
    }

    // Music can take a few seconds to load its library after opening.
    func autoplay(_ name: String, tries: Int = 5) {
        if play(playlist: name) || denied || tries <= 1 { return }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            autoplay(name, tries: tries - 1)
        }
    }

    @Published var picking = false
    @Published var names: [String] = []
    @Published var current = ""

    func openPicker() {
        names = playlists()
        current = musicRunning ? run("tell application \"Music\" to get name of current playlist")?.stringValue ?? "" : ""
        picking = true
    }

    func pick(_ name: String) {
        picking = false
        play(playlist: name)
    }

    func command(_ c: String) {
        _ = run("tell application \"Music\" to \(c)")
        refresh()
    }
}

struct Record: View {
    let art: NSImage?
    let title: String
    let artist: String

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.04))
            ForEach(0..<22, id: \.self) { i in
                Circle().stroke(Color.white.opacity(i % 5 == 0 ? 0.14 : 0.05), lineWidth: 0.7)
                    .padding(5 + CGFloat(i) * 2.5)
            }
            // Picture label
            ZStack {
                if let art {
                    Image(nsImage: art).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(width: 164, height: 164).clipShape(Circle())
            .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 2))
            curved(title.uppercased(), radius: 93, center: 0, size: 11, weight: .bold)
            curved(artist.uppercased(), radius: 93, center: 180, size: 9, weight: .medium)
            Circle().fill(Color(white: 0.85)).frame(width: 12, height: 12)
            Circle().fill(.black).frame(width: 4, height: 4)
        }
        .frame(width: 280, height: 280)
    }

    // Text bent around the label so it turns with the disc.
    func curved(_ text: String, radius: CGFloat, center: Double, size: CGFloat, weight: Font.Weight) -> some View {
        let chars = Array(text.count > 34 ? text.prefix(33) + "…" : Substring(text))
        let step = Double(size * 0.82 / radius) * 180 / .pi
        return ZStack {
            ForEach(chars.indices, id: \.self) { i in
                Text(String(chars[i])).font(.system(size: size, weight: weight, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(y: -radius)
                    .rotationEffect(.degrees(center + (Double(i) - Double(chars.count - 1) / 2) * step))
            }
        }
    }
}

// The record drawn from keyboard characters; two bright wedges show it turning.
struct AsciiRecord: View {
    @ObservedObject var player: Player
    let columns: Int
    let cell: CGFloat
    var arm: Double? = nil  // song progress while the needle is down

    var body: some View {
        let side = CGFloat(columns) * cell
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !player.playing)) { context in
            let turn = player.angle(at: context.date) * .pi / 180
            Canvas { g, _ in
                let r = side / 2
                let rows = Int(side / (cell * 1.35))
                let rowHeight = side / CGFloat(rows)
                func put(_ c: String, _ x: CGFloat, _ y: CGFloat, _ opacity: Double) {
                    g.draw(Text(c).font(.system(size: cell * 1.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white.opacity(opacity)), at: CGPoint(x: x, y: y))
                }
                for row in 0..<rows {
                    for col in 0..<columns {
                        let x = (CGFloat(col) + 0.5) * cell, y = (CGFloat(row) + 0.5) * rowHeight
                        let d = hypot(x - r, y - r) / r
                        if d > 1 || d < 0.08 { continue }
                        let a = atan2(Double(y - r), Double(x - r))
                        // Stroke follows the groove: the tangent at this point.
                        var t = (a + .pi / 2).truncatingRemainder(dividingBy: .pi)
                        if t < 0 { t += .pi }
                        let stroke = ["-", "\\", "|", "/"][Int((t / (.pi / 4)).rounded()) % 4]
                        let shine = pow(abs(cos(a - turn)), 8)
                        if d > 0.93 { put(stroke, x, y, 1) }
                        else if d > 0.46 { put(stroke, x, y, 0.28 + 0.7 * shine) }
                        else if d > 0.38 { put("=", x, y, 0.9) }
                        else { put(cos(2 * (a - turn)) > 0 ? ":" : ".", x, y, 0.6) }
                    }
                }
                put("(o)", r, r, 1)
                if let arm {
                    let from = CGPoint(x: side - cell, y: cell)
                    let to = CGPoint(x: side * (0.93 - 0.12 * arm), y: side * (0.6 + 0.1 * arm))
                    var line = Path(); line.move(to: from); line.addLine(to: to)
                    g.stroke(line, with: .color(.black), lineWidth: cell * 2)
                    for i in 0...14 {
                        let f = CGFloat(i) / 14
                        put("/", from.x + (to.x - from.x) * f, from.y + (to.y - from.y) * f, 1)
                    }
                    put("[@]", from.x - cell, from.y, 1)
                    put("[#]", to.x, to.y + cell, 1)
                }
            }
        }
        .frame(width: side, height: side)
    }
}

struct ContentView: View {
    @ObservedObject var player: Player
    @AppStorage("mini") private var mini = false
    @AppStorage("digital") private var digital = false
    @AppStorage("ghost") private var ghost = false

    private var small: Bool { mini && !player.picking }  // the picker needs the full size

    var body: some View {
        Group { if small { compact } else { full } }
            .foregroundStyle(.white)
            .fontDesign(digital ? .monospaced : nil)
            .background {
                ZStack {
                    Color(red: 0.09, green: 0.08, blue: 0.1)
                    if digital { Color.black }
                    else if let art = player.art {
                        Image(nsImage: art).resizable().scaledToFill().blur(radius: 60).opacity(0.5)
                    }
                }
            }
            .overlay { if player.picking { PlaylistPicker(player: player).fontDesign(digital ? .monospaced : nil).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .grayscale(digital ? 1 : 0)
            .clipShape(RoundedRectangle(cornerRadius: digital ? 6 : 24, style: .continuous))
            .overlay { if digital { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white.opacity(0.5), lineWidth: 1) } }
            .animation(.spring(duration: 0.35), value: player.picking)
    }

    private var progress: Double { player.track.duration > 0 ? min(player.position / player.track.duration, 1) : 0 }

    var closeButton: some View { icon("xmark.circle.fill", "Hide") { NSApp.keyWindow?.orderOut(nil) } }
    var modeButton: some View {
        icon(digital ? "opticaldisc.fill" : "terminal", digital ? "Vinyl mode" : "Digital mode") { digital.toggle() }
    }
    var ghostButton: some View {
        icon(ghost ? "eye.fill" : "eye.slash", ghost ? "Turn off transparency (hold Control to click)" : "Transparency mode: clicks pass through. Hold Control to use the player") { ghost.toggle() }
    }
    var sizeButton: some View {
        icon(mini ? "arrow.up.left.and.arrow.down.right" : "minus.circle.fill", mini ? "Full size" : "Minimize") { mini.toggle() }
    }
    func icon(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16, height: 16).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.45)).help(help)
    }

    var compact: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) { closeButton; Spacer(); ghostButton; modeButton; sizeButton }
            HStack(spacing: 12) {
                Group {
                    if digital { AsciiRecord(player: player, columns: 19, cell: 4.4) }
                    else {
                        TimelineView(.animation(paused: !player.playing)) { context in
                            Record(art: player.art, title: "", artist: "")
                                .rotationEffect(.degrees(player.angle(at: context.date)))
                        }
                        .scaleEffect(0.3).frame(width: 84, height: 84)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { player.openPicker() }
                .help("Click the record to choose a playlist")
                VStack(alignment: .leading, spacing: 4) {
                    Text(player.track.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(player.track.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    bar(columns: 24)
                    controls(spacing: 22, small: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            messages
        }
        .padding(12)
        .frame(width: 300)
    }

    @ViewBuilder var messages: some View {
        if let notice = player.notice {
            Text(notice).font(.system(size: 11)).foregroundStyle(.orange).multilineTextAlignment(.center)
        }
        if player.denied {
            Text("Allow access: System Settings › Privacy & Security › Automation › VinylPop › Music")
                .font(.system(size: 11)).foregroundStyle(.orange).multilineTextAlignment(.center)
        }
    }

    @ViewBuilder func bar(columns: Int) -> some View {
        if digital {
            let done = Int(progress * Double(columns))
            Text("[" + String(repeating: "/", count: done) + String(repeating: "-", count: columns - done) + "]")
                .font(.system(size: 10, design: .monospaced)).lineLimit(1).fixedSize()
        } else {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white.opacity(0.85)).frame(width: g.size.width * progress)
                }
            }.frame(height: 4)
        }
    }

    func controls(spacing: CGFloat, small: Bool) -> some View {
        HStack(spacing: spacing) {
            control("backward.fill", "<<", small ? 12 : 18) { player.command("previous track") }
            control(player.playing ? "pause.circle.fill" : "play.circle.fill", player.playing ? "[||]" : "[ >]", small ? 24 : 46) { player.command("playpause") }
            control("forward.fill", ">>", small ? 12 : 18) { player.command("next track") }
        }
    }

    func control(_ symbol: String, _ ascii: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if digital { Text(ascii).font(.system(size: size > 20 ? size * 0.55 : size, weight: .bold, design: .monospaced)).frame(height: size) }
            else { Image(systemName: symbol).font(.system(size: size)) }
        }.buttonStyle(.plain)
    }

    var full: some View {
        VStack(spacing: 14) {
            ZStack {
                Text(digital ? "-/ NOW SPINNING /-" : "NOW SPINNING").font(.system(size: 10, weight: .semibold)).tracking(digital ? 1 : 3).foregroundStyle(.white.opacity(0.5))
                HStack(spacing: 8) { closeButton; Spacer(); ghostButton; modeButton; sizeButton }
            }
            ZStack(alignment: .topTrailing) {
                if digital {
                    AsciiRecord(player: player, columns: 45, cell: 6.2, arm: player.playing ? progress : nil)
                        .frame(width: 280, height: 280)
                } else {
                TimelineView(.animation(paused: !player.playing)) { context in
                    Record(art: player.art, title: player.track.title, artist: player.track.artist)
                        .rotationEffect(.degrees(player.angle(at: context.date)))
                }
                // Fixed light glare over the turning disc
                Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.09), .clear, .clear], center: .center))
                    .frame(width: 280, height: 280).allowsHitTesting(false)
                tonearm(angle: player.playing ? 3 + 15 * progress : -14)
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
            .contentShape(Rectangle())
            .onTapGesture { player.openPicker() }
            .help("Click the record to choose a playlist")
            VStack(spacing: 3) {
                Text(player.track.title).font(.system(size: 18, weight: .semibold, design: .serif))
                Text([player.track.artist, player.track.album].filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1)
            messages
            VStack(spacing: 4) {
                bar(columns: 46)
                HStack { Text(time(player.position)); Spacer(); Text(time(player.track.duration)) }
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
            }
            controls(spacing: 34, small: false)
        }
        .padding(20)
        .frame(width: 340)
    }

    func tonearm(angle: Double) -> some View {
        // Pivot sits at the top of a 24 x 180 box.
        ZStack(alignment: .top) {
            Capsule().fill(LinearGradient(colors: [.white, .gray], startPoint: .leading, endPoint: .trailing))
                .frame(width: 5, height: 150).offset(y: 12)
            headshell.offset(y: 144)
            Circle().fill(Color(white: 0.55)).frame(width: 24, height: 24)
            Circle().fill(Color(white: 0.2)).frame(width: 8, height: 8).offset(y: 8)
        }
        .frame(width: 24, height: 180, alignment: .top)
        .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 12.0 / 180))
        .offset(x: 8, y: -6)
        .animation(.easeInOut(duration: 0.9), value: angle)
    }

    var headshell: some View {
        let chrome = LinearGradient(colors: [Color(white: 0.95), Color(white: 0.55), Color(white: 0.8)], startPoint: .leading, endPoint: .trailing)
        let gold = Color(red: 0.86, green: 0.69, blue: 0.38)
        return ZStack(alignment: .top) {
            // Finger lift
            Capsule().fill(chrome).frame(width: 13, height: 2.5).rotationEffect(.degrees(-20)).offset(x: 13, y: 14)
            // Cartridge body, peeking out below the shell
            RoundedRectangle(cornerRadius: 2).fill(LinearGradient(colors: [Color(red: 0.75, green: 0.12, blue: 0.14), Color(red: 0.4, green: 0.03, blue: 0.07)], startPoint: .top, endPoint: .bottom))
                .frame(width: 14, height: 13).offset(y: 30)
            // Stylus
            Capsule().fill(chrome).frame(width: 2, height: 7).offset(y: 42)
            Circle().fill(.white).frame(width: 3, height: 3).shadow(color: .white, radius: 2).offset(y: 47)
            // Collar and shell
            RoundedRectangle(cornerRadius: 1.5).fill(chrome).frame(width: 9, height: 7)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 5, bottomTrailingRadius: 5, topTrailingRadius: 3)
                .fill(chrome).frame(width: 18, height: 28).offset(y: 6)
                .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            Rectangle().fill(.black.opacity(0.3)).frame(width: 9, height: 0.7).offset(y: 9)
            // Mounting screws and lead wires
            HStack(spacing: 6) { ForEach(0..<2, id: \.self) { _ in
                Circle().fill(gold).frame(width: 4, height: 4).overlay(Rectangle().fill(.black.opacity(0.6)).frame(width: 3, height: 0.6))
            } }.offset(y: 22)
            HStack(spacing: 1.5) { ForEach(Array([Color.red, .green, .blue, .white].enumerated()), id: \.offset) { _, c in
                Rectangle().fill(c).frame(width: 1, height: 8)
            } }.offset(y: 12)
        }
        .frame(width: 24, height: 52, alignment: .top)
    }

    func time(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

struct PlaylistPicker: View {
    @ObservedObject var player: Player
    var flat = false  // snapshots can't draw scroll views or text fields
    @State private var query = ""
    @State private var hover: Int?
    @FocusState private var searching: Bool

    private var shown: [String] {
        query.isEmpty ? player.names : player.names.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Playlists").font(.system(size: 22, weight: .semibold, design: .serif))
                Spacer()
                Button { player.picking = false } label: { Image(systemName: "chevron.down.circle.fill").font(.system(size: 20)) }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5)).keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                if flat { Text("Search").foregroundStyle(.white.opacity(0.4)); Spacer() }
                else {
                    TextField("Search", text: $query).textFieldStyle(.plain).focused($searching)
                        .onSubmit { if let first = shown.first { player.pick(first) } }
                }
            }
            .font(.system(size: 13)).padding(10)
            .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if shown.isEmpty {
                Text(player.names.isEmpty ? "No playlists found" : "No matches")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).frame(maxHeight: .infinity)
            } else if flat {
                rows.frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView { rows }
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Color(red: 0.09, green: 0.08, blue: 0.1))
        .onAppear { searching = true }
    }

    private var rows: some View {
        VStack(spacing: 4) {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, name in
                let on = name == player.current
                let hue = Double(name.unicodeScalars.reduce(0) { $0 + Int($1.value) } * 47 % 360) / 360
                Button { player.pick(name) } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(.black)
                            Circle().stroke(.white.opacity(0.15), lineWidth: 0.7).padding(4)
                            Circle().fill(Color(hue: hue, saturation: 0.6, brightness: 0.9)).frame(width: 16, height: 16)
                            Circle().fill(.black).frame(width: 3, height: 3)
                        }.frame(width: 36, height: 36)
                        Text(name).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                        Spacer()
                        if on { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.orange) }
                        else if hover == i { Image(systemName: "play.fill") }
                    }
                    .padding(8)
                    .background(.white.opacity(on ? 0.14 : hover == i ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in if inside { hover = i } else if hover == i { hover = nil } }
            }
        }
    }
}

final class Popup: NSPanel {
    override var canBecomeKey: Bool { true }

    // In transparency mode, Control-click must act as a normal click, not a right-click.
    override func sendEvent(_ e: NSEvent) {
        if UserDefaults.standard.bool(forKey: "ghost"), e.modifierFlags.contains(.control),
           [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(e.type),
           let plain = NSEvent.mouseEvent(with: e.type, location: e.locationInWindow,
                                          modifierFlags: e.modifierFlags.subtracting(.control),
                                          timestamp: e.timestamp, windowNumber: e.windowNumber, context: nil,
                                          eventNumber: e.eventNumber, clickCount: e.clickCount, pressure: e.pressure) {
            super.sendEvent(plain)
        } else {
            super.sendEvent(e)
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let player = Player()
    var panel: Popup!
    var item: NSStatusItem!
    var watching = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        let host = NSHostingView(rootView: ContentView(player: player))
        panel = Popup(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let f = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: f.maxX - panel.frame.width - 20, y: f.maxY - 12))
        }
        panel.makeKeyAndOrderFront(nil)

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "opticaldisc.fill", accessibilityDescription: "VinylPop")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show / Hide Record Player", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Transparency Mode On / Off", action: #selector(toggleGhost), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit VinylPop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        DistributedNotificationCenter.default().addObserver(player, selector: #selector(Player.musicChanged(_:)),
                                                            name: NSNotification.Name("com.apple.Music.playerInfo"), object: nil)
        // Grow or shrink with the layout, keeping the top right corner in place.
        let fit = { [unowned self] in
            let size = host.fittingSize
            guard size.height > 0, size != panel.frame.size else { return }
            let f = panel.frame
            panel.setFrame(NSRect(x: f.maxX - size.width, y: f.maxY - size.height, width: size.width, height: size.height), display: true)
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { fit() }
        }
        player.$picking.sink { _ in DispatchQueue.main.async { fit() } }.store(in: &watching)
        // Polling the Control key needs no extra permission, unlike watching the keyboard.
        let ghosting = Timer(timeInterval: 0.08, repeats: true) { [unowned self] _ in
            MainActor.assumeIsolated {
                // Stay solid while the playlist picker is open, and don't let go mid-drag.
                if NSEvent.pressedMouseButtons != 0 { return }
                let through = UserDefaults.standard.bool(forKey: "ghost") && !player.picking
                    && !NSEvent.modifierFlags.contains(.control)
                if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
                let alpha: CGFloat = through ? 0.35 : 1
                if panel.alphaValue != alpha { panel.alphaValue = alpha }
            }
        }
        RunLoop.main.add(ghosting, forMode: .common)
        // Off unless chosen: defaults write local.vinylpop playlist "Name"
        if let name = UserDefaults.standard.string(forKey: "playlist"), !name.isEmpty { player.autoplay(name) }
        else { player.refresh() }  // show what's already playing, without opening Music
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [player] _ in
            MainActor.assumeIsolated {
                player.tick()
                fit()  // message lines change the height too
            }
        }
    }

    @objc func toggleGhost() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "ghost"), forKey: "ghost")
    }

    @objc func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }
}

@main struct Main {
    @MainActor static func main() {
        // --snapshot <file>: render with sample data, for checking the design.
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--snapshot" {
            let p = Player()
            p.track = Track(id: "x", title: "Midnight Sample Song", artist: "The Test Pressings", album: "Side A", duration: 214)
            p.position = 80
            p.setPlaying(true)
            p.names = ["Study", "Chill Evenings", "Road Trip", "Jazz Classics", "Workout"]
            p.current = "Study"
            let picker = ProcessInfo.processInfo.environment["PICKER"] != nil
            for key in ["mini", "digital"] {
                UserDefaults.standard.setVolatileDomain(
                    UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                        .merging([key: ProcessInfo.processInfo.environment[key] != nil]) { $1 },
                    forName: UserDefaults.argumentDomain)
            }
            let r = ImageRenderer(content: ContentView(player: p).overlay {
                if picker { PlaylistPicker(player: p, flat: true).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)) }
            })
            r.scale = 2
            let rep = NSBitmapImageRep(cgImage: r.cgImage!)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

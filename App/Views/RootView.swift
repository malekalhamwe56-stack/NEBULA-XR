import AVFoundation
import NebulaCore
import SwiftUI
import UIKit
import os

/// Graphite surfaces with one warm accent. Black stays black: it is transparent on the glasses.
enum Theme {
    static let background = Color(red: 0.035, green: 0.037, blue: 0.043)
    static let card = Color(red: 0.078, green: 0.082, blue: 0.094)
    static let raised = Color(red: 0.125, green: 0.130, blue: 0.148)
    static let line = Color.white.opacity(0.07)
    static let accent = Color(red: 0.98, green: 0.74, blue: 0.36)
}

/// Looks up a string that is held in a variable in Localizable.xcstrings.
func L(_ key: String) -> LocalizedStringKey { LocalizedStringKey(key) }

extension View {
    func nebulaList() -> some View {
        scrollContentBackground(.hidden).background(Theme.background)
    }
}

#if DEBUG
/// Lets the Simulator check draw the glasses' home screen: -tab space
let showsGlassesHome = UserDefaults.standard.string(forKey: "tab") == "space"
#endif

struct RootView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var headsUp = HeadsUp.shared
    @ObservedObject private var together = Together.shared

    var body: some View {
        TabView(selection: $model.tab) {
            HomeView()
                .tabItem { Label("Space", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.home)
            CinemaView()
                .tabItem { Label("Cinema", systemImage: "play.tv.fill") }
                .tag(AppTab.cinema)
            EnhanceView()
                .tabItem { Label("Picture", systemImage: "slider.horizontal.3") }
                .tag(AppTab.enhance)
            MoreView()
                .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver.fill") }
                .tag(AppTab.more)
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .onAppear { HeadsUp.shared.start() }
        #if DEBUG
        .overlay { if showsGlassesHome { GlassesHomeView().ignoresSafeArea() } }
        #endif
        .overlay(alignment: .top) {
            if !headsUp.notice.isEmpty {
                Text(verbatim: headsUp.notice)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.top, 8)
            }
        }
        .alert("Allow this person to join?", isPresented: Binding(
            get: { together.invitation != nil },
            set: { if !$0 { together.invitation = nil } }), presenting: together.invitation) { invitation in
            Button("Allow") { invitation.reply(true) }
            Button("Refuse", role: .cancel) { invitation.reply(false) }
        } message: { invitation in
            Text(verbatim: invitation.name)
        }
    }
}

struct StatusView: View {
    @ObservedObject private var display = DisplayCoordinator.shared

    var body: some View {
        List {
            Section {
                if let info = display.info {
                    LabeledContent("Resolution") { Text(verbatim: "\(info.width) × \(info.height)") }
                    LabeledContent("Maximum refresh") { Text(verbatim: "\(info.maximumFPS) Hz") }
                    if display.measuredFPS > 0 {
                        LabeledContent("Measured") { Text(verbatim: "\(display.measuredFPS) fps") }
                    }
                    LabeledContent("Showing") { Text(L(display.content.title)) }
                } else {
                    Label("Connect the glasses with a USB-C cable", systemImage: "cable.connector")
                }
                LabeledContent("Audio output") {
                    Text(verbatim: AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "—")
                }
            } header: {
                Text("Glasses")
            } footer: {
                Text("iOS reports a connected display but not its brand.")
            }
            Section("This iPhone") {
                TimelineView(.periodic(from: .now, by: 2)) { context in DeviceRows(now: context.date) }
            }
        }
        .nebulaList()
        .navigationTitle("Glasses and iPhone")
    }
}

struct DeviceRows: View {
    @ObservedObject private var model = AppModel.shared
    let now: Date

    private var temperature: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Very hot"
        @unknown default: return "Hot"
        }
    }

    private var level: String {
        switch model.tier {
        case .full: return "Full"
        case .reduced: return "Reduced"
        case .minimal: return "Minimal"
        }
    }

    var body: some View {
        let battery = UIDevice.current.batteryLevel
        VStack(spacing: 10) {
            LabeledContent("Temperature") { Text(L(temperature)) }
            LabeledContent("Battery") {
                Text(verbatim: battery >= 0 ? "\(Int(battery * 100))%" : "—")
            }
            LabeledContent("Memory available") {
                Text(verbatim: ByteCountFormatter.string(
                    fromByteCount: Int64(os_proc_available_memory()), countStyle: .memory))
            }
            LabeledContent("Processing level") { Text(L(level)) }
        }
    }
}

struct ProfileName: View {
    let profile: Profile

    var body: some View {
        if profile.isBuiltIn {
            Text(L(profile.name))
        } else {
            Text(verbatim: profile.name)
        }
    }
}

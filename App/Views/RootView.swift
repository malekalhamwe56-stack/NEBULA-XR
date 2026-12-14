import AVFoundation
import NebulaCore
import SwiftUI
import UIKit
import os

enum Theme {
    static let background = Color(red: 0.03, green: 0.035, blue: 0.055)
    static let card = Color(red: 0.09, green: 0.10, blue: 0.14)
    static let blue = Color(red: 0.31, green: 0.55, blue: 1.0)
    static let violet = Color(red: 0.55, green: 0.40, blue: 1.0)
    static let cyan = Color(red: 0.35, green: 0.85, blue: 0.95)
}

/// Looks up a string that is held in a variable in Localizable.xcstrings.
func L(_ key: String) -> LocalizedStringKey { LocalizedStringKey(key) }

extension View {
    func nebulaList() -> some View {
        scrollContentBackground(.hidden).background(Theme.background)
    }
}

struct RootView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var headsUp = HeadsUp.shared
    @ObservedObject private var together = Together.shared

    var body: some View {
        TabView(selection: $model.tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)
            CinemaView()
                .tabItem { Label("Cinema", systemImage: "film") }
                .tag(AppTab.cinema)
            StreamingView()
                .tabItem { Label("Streaming", systemImage: "play.tv") }
                .tag(AppTab.streaming)
            EnhanceView()
                .tabItem { Label("Enhance", systemImage: "slider.horizontal.3") }
                .tag(AppTab.enhance)
            MoreView()
                .tabItem { Label("More", systemImage: "ellipsis") }
                .tag(AppTab.more)
        }
        .tint(Theme.cyan)
        .preferredColorScheme(.dark)
        .onAppear { HeadsUp.shared.start() }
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

struct HomeView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var library = LibraryStore.shared

    var body: some View {
        NavigationStack {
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

                Section("Continue watching") {
                    if let video = library.index.lastPlayed {
                        Button {
                            model.tab = .cinema
                            Task { await PlayerEngine.shared.open(video) }
                        } label: {
                            Label(video.title, systemImage: "play.circle.fill")
                        }
                    } else {
                        Text("Nothing played yet").foregroundStyle(.secondary)
                    }
                }

                Section("Picture") {
                    Toggle("Enhancement", isOn: $model.enhancementOn)
                    Menu {
                        ForEach(model.profiles.all) { profile in
                            Button { model.apply(profile) } label: { ProfileName(profile: profile) }
                        }
                    } label: {
                        Label("Choose a profile", systemImage: "camera.filters")
                    }
                }

                Section("This iPhone") {
                    TimelineView(.periodic(from: .now, by: 2)) { context in DeviceRows(now: context.date) }
                }
            }
            .nebulaList()
            .navigationTitle("NEBULA XR")
        }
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

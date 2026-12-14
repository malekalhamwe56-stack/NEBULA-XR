import Combine
import Foundation
import MultipeerConnectivity
import NebulaCore
import UIKit

/// Watching together with friends nearby: each iPhone plays its own copy of the video
/// and only play, pause and position are shared, encrypted, over the local network.
@MainActor
final class Together: NSObject, ObservableObject {
    static let shared = Together()

    struct Invitation: Identifiable {
        let id = UUID()
        let name: String
        let reply: (Bool) -> Void
    }

    @Published private(set) var hosting = false
    @Published private(set) var searching = false
    @Published private(set) var hosts: [MCPeerID] = []
    @Published private(set) var peers: [String] = []
    @Published private(set) var note = ""
    @Published var invitation: Invitation?

    private static let service = "nebulaxr-sync"
    private let me = MCPeerID(displayName: UIDevice.current.name)
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var timer: Timer?

    private func makeSession() -> MCSession {
        if let session { return session }
        let new = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        new.delegate = self
        session = new
        return new
    }

    func host() {
        stop()
        _ = makeSession()
        let advertiser = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: nil, serviceType: Self.service)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
        hosting = true
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in Together.shared.broadcast() }
        }
    }

    func search() {
        stop()
        _ = makeSession()
        let browser = MCNearbyServiceBrowser(peer: me, serviceType: Self.service)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
        searching = true
    }

    func join(_ peer: MCPeerID) {
        browser?.invitePeer(peer, to: makeSession(), withContext: nil, timeout: 30)
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        timer?.invalidate()
        advertiser = nil
        browser = nil
        session = nil
        timer = nil
        hosting = false
        searching = false
        hosts = []
        peers = []
        note = ""
    }

    /// Only the host sends, so there is one source of truth.
    private func broadcast() {
        let player = PlayerEngine.shared
        guard hosting, let session, !session.connectedPeers.isEmpty, let video = player.video else { return }
        let message = SyncMessage(title: video.title, playing: player.isPlaying, position: player.time)
        try? session.send(message.encoded(), toPeers: session.connectedPeers, with: .reliable)
    }

    private func follow(_ message: SyncMessage) {
        let player = PlayerEngine.shared
        guard searching, player.video != nil else {
            note = "Open your copy of the same video in Cinema"
            return
        }
        note = "In step with your friend"
        if let position = message.correction(localPosition: player.time) { player.seek(to: position) }
        if message.playing != player.isPlaying { player.togglePlay() }
    }
}

extension Together: MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let names = session.connectedPeers.map(\.displayName)
        Task { @MainActor in self.peers = names }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = SyncMessage.decode(data) else { return }
        Task { @MainActor in self.follow(message) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String,
                             fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                             fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                             fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?,
                                invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let name = peerID.displayName
        nonisolated(unsafe) let handler = invitationHandler
        Task { @MainActor in
            // Nobody joins without the host saying yes.
            self.invitation = Invitation(name: name) { accept in
                handler(accept, accept ? self.makeSession() : nil)
            }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID,
                             withDiscoveryInfo info: [String: String]?) {
        nonisolated(unsafe) let peer = peerID
        Task { @MainActor in
            if !self.hosts.contains(peer) { self.hosts.append(peer) }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        nonisolated(unsafe) let peer = peerID
        Task { @MainActor in self.hosts.removeAll { $0 == peer } }
    }
}

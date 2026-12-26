//
//  LiveSessionObserver.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
@preconcurrency import WebRTC

/// Forwards WebRTC callbacks, which arrive on its own threads, in order.
final class LiveSessionObserver: NSObject, Sendable {
    enum Signal {
        case gatheredCandidates
        case connectionFailed
        case message(Data)
        case channelClosed
    }

    let signals: AsyncStream<Signal>
    private let continuation: AsyncStream<Signal>.Continuation

    override init() {
        (signals, continuation) = AsyncStream.makeStream()
        super.init()
    }

    func finish() {
        continuation.finish()
    }
}

extension LiveSessionObserver: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete {
            continuation.yield(.gatheredCandidates)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        // `disconnected` may still recover.
        if newState == .failed {
            continuation.yield(.connectionFailed)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
    }

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
    }
}

extension LiveSessionObserver: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .closed {
            continuation.yield(.channelClosed)
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        continuation.yield(.message(buffer.data))
    }
}

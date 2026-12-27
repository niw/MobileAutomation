//
//  FakeLiveServer.swift
//  VoiceSupportTests
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import Synchronization
@preconcurrency import WebRTC

/// The other end of a call, in this process. It sends one request, and confirms
/// the end of the session.
final class FakeLiveServer: NSObject, Sendable {
    private struct State {
        var factory: RTCPeerConnectionFactory?
        var peerConnection: RTCPeerConnection?
        var dataChannel: RTCDataChannel?
        var receivedTypes: [String] = []
    }

    private let state = Mutex(State())
    private let gathered = AsyncStream<Void>.makeStream()

    var receivedTypes: [String] {
        state.withLock(\.receivedTypes)
    }

    func answer(to offer: String) async throws -> String {
        let factory = RTCPeerConnectionFactory()
        // A firewall or VPN may drop what this computer sends to its own address
        // in any other network.
        let options = RTCPeerConnectionFactoryOptions()
        options.ignoreLoopbackNetworkAdapter = false
        factory.setOptions(options)
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peerConnection = factory.peerConnection(
            with: configuration,
            constraints: constraints,
            delegate: self
        ) else {
            throw URLError(.unknown)
        }
        state.withLock {
            $0.factory = factory
            $0.peerConnection = peerConnection
        }
        try await peerConnection.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer))
        // Without audio in either direction, the test uses no microphone.
        for transceiver in peerConnection.transceivers {
            transceiver.setDirection(.inactive, error: nil)
        }
        let answer = try await peerConnection.answer(for: constraints)
        try await peerConnection.setLocalDescription(answer)
        for await _ in gathered.stream {
            break
        }
        return peerConnection.localDescription?.sdp ?? ""
    }

    private func send(_ json: String, on dataChannel: RTCDataChannel) {
        dataChannel.sendData(RTCDataBuffer(data: Data(json.utf8), isBinary: false))
    }
}

extension FakeLiveServer: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete {
            gathered.continuation.yield()
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        dataChannel.delegate = self
        state.withLock {
            $0.dataChannel = dataChannel
        }
        send(#"{"type":"session.started"}"#, on: dataChannel)
        send(
            #"{"type":"session.input_transcript.delta","delta":"Open Settings","start_ms":0,"end_ms":900}"#,
            on: dataChannel
        )
        send(
            #"{"type":"session.delegation.created","offset_ms":1000,"delegation":{"id":"item_1","target":"client"}}"#,
            on: dataChannel
        )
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

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
    }
}

extension FakeLiveServer: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let object = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any]
        let type = object?["type"] as? String ?? ""
        state.withLock {
            $0.receivedTypes.append(type)
        }
        if type == "session.close" {
            send(#"{"type":"session.closed"}"#, on: dataChannel)
        }
    }
}

/// Lets `FakeLiveServer` answer the request that creates the session.
final class FakeLiveURLProtocol: URLProtocol, @unchecked Sendable {
    static let server = FakeLiveServer()

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let body = request.bodyData
        Task {
            do {
                let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
                let offer = (object?["transport"] as? [String: Any])?["sdp"] as? String ?? ""
                let answer = try await Self.server.answer(to: offer)
                let data = try JSONSerialization.data(
                    withJSONObject: ["transport": ["type": "webrtc", "sdp": answer]]
                )
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 201,
                    httpVersion: nil,
                    headerFields: nil
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {
    }
}

extension URLRequest {
    /// The body as `URLProtocol` gets it.
    var bodyData: Data {
        guard let stream = httpBodyStream else {
            return httpBody ?? Data()
        }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        stream.open()
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            body.append(contentsOf: buffer[..<count])
        }
        stream.close()
        return body
    }
}

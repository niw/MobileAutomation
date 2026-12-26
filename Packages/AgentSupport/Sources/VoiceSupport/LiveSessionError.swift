//
//  LiveSessionError.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

public enum LiveSessionError: Error, Sendable, Hashable {
    case setupFailed
    case rejected(statusCode: Int, message: String?)
    case failed(message: String)
    case timedOut
    case connectionLost
}

extension LiveSessionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .setupFailed:
            "The voice call could not be set up."
        case .rejected(let statusCode, let message):
            "OpenAI rejected the voice call (\(statusCode)). \(message ?? "")"
        case .failed(let message):
            "The voice call failed. \(message)"
        case .timedOut:
            "The voice call could not connect in time."
        case .connectionLost:
            "The voice call was disconnected."
        }
    }
}

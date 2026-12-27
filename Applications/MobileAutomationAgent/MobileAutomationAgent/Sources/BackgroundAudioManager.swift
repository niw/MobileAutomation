//
//  BackgroundAudioManager.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import AVFoundation
import Foundation

/// Keeps the app running in the background by playing audio. The floating window
/// needs the same already before the app enters the background.
///
/// A voice call does the same by itself, and has its own audio session
/// settings. Changing or deactivating the session would break the call, so this
/// leaves the session alone during one.
@MainActor
final class BackgroundAudioManager {
    var isInBackground: Bool = false {
        didSet {
            update()
        }
    }

    var isFloatingWindowReady: Bool = false {
        didSet {
            update()
        }
    }

    var isInCall: Bool = false {
        didSet {
            update()
        }
    }

    private let audioPlayer: AVPlayer
    private var isPlaying: Bool = false

    init() {
        let playerItem = AVPlayerItem(url: URL(fileURLWithPath: ""))
        audioPlayer = AVPlayer(playerItem: playerItem)
    }

    private func update() {
        let shouldPlay = (isInBackground || isFloatingWindowReady) && !isInCall
        guard shouldPlay != isPlaying else {
            return
        }
        isPlaying = shouldPlay
        if shouldPlay {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .default, options: .mixWithOthers)
            try audioSession.setActive(true)
        } catch {
            print("Error starting background audio: \(error)")
        }
        audioPlayer.play()
    }

    private func stop() {
        audioPlayer.pause()
        guard !isInCall else {
            return
        }
        do {
            try AVAudioSession.sharedInstance().setActive(false)
        } catch {
            print("Error stopping background audio: \(error)")
        }
    }
}

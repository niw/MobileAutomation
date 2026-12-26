//
//  PointerTarget.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import SwiftUI
import UIKit

/// A place in this app to click with the controller, to find out if its clicks
/// have an effect on this device.
@MainActor
final class PointerTarget {
    /// Lets the layout settle, so that the target no longer moves.
    private static let layoutDelay: Duration = .milliseconds(400)
    private static let timeout: Duration = .seconds(1)
    private static let pollInterval: Duration = .milliseconds(50)

    fileprivate weak var view: UIView?

    private var isTapped = false

    fileprivate func didTap() {
        isTapped = true
    }

    /// Calls `click` with the position of the target, and returns whether the
    /// click arrived. The position is from 0 to 1 on each axis of the screen.
    func receivesClick(_ click: (CGPoint) async throws -> Void) async throws -> Bool {
        try await Task.sleep(for: Self.layoutDelay)
        guard let position = clickablePosition else {
            throw AgentRunError(errorDescription: "Keep the Test button visible during the test.")
        }
        // Ignores an earlier tap by the user.
        isTapped = false
        try await click(position)
        let deadline = ContinuousClock.now + Self.timeout
        while !isTapped, ContinuousClock.now < deadline {
            try await Task.sleep(for: Self.pollInterval)
        }
        return isTapped
    }

    /// `nil` if a click would reach something else than the target.
    private var clickablePosition: CGPoint? {
        guard let view,
              let window = view.window,
              let scene = window.windowScene,
              scene.activationState == .foregroundActive
        else {
            return nil
        }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard window.hitTest(view.convert(center, to: window), with: nil) === view else {
            return nil
        }
        let screen = scene.screen.coordinateSpace
        let point = view.convert(center, to: screen)
        return CGPoint(x: point.x / screen.bounds.width, y: point.y / screen.bounds.height)
    }
}

struct PointerTargetView: UIViewRepresentable {
    @MainActor
    final class Coordinator: NSObject {
        private let target: PointerTarget

        init(target: PointerTarget) {
            self.target = target
        }

        @objc
        func didTap() {
            target.didTap()
        }
    }

    var target: PointerTarget

    func makeCoordinator() -> Coordinator {
        Coordinator(target: target)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.addGestureRecognizer(
            UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.didTap))
        )
        target.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
    }
}

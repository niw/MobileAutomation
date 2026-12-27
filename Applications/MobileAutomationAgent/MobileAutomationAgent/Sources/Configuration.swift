//
//  Configuration.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import AgentSupport
import Foundation

/// Which language-model backend drives the agent loop. Stored as a raw
/// string in `UserDefaults` so future cases (e.g. `.openai`) just slot in.
enum AgentProvider: String, CaseIterable, Identifiable {
    case anthropic
    case openai
    case foundationModel

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .foundationModel: "Foundation Model"
        }
    }
}

enum EffortSetting: String, CaseIterable, Identifiable {
    case modelDefault
    case low
    case medium
    case high

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .modelDefault: "Model Default"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    var value: AgentEffort? {
        switch self {
        case .modelDefault: nil
        case .low: .low
        case .medium: .medium
        case .high: .high
        }
    }
}

enum Configuration {
    enum UserDefaultsKey {
        static let provider = "agentProvider"
        static let promptProfile = "agentPromptProfile"
        static let anthropicModel = "anthropicModel"
        static let openaiModel = "openaiModel"
        static let agentMaxSteps = "agentMaxSteps"
        static let agentMaxTokens = "agentMaxTokens"
        static let effort = "agentEffort"
        static let isFastModeEnabled = "agentFastModeEnabled"
        static let isVoiceCallEnabled = "voiceCallEnabled"
        static let isFloatingTranscriptEnabled = "floatingTranscriptEnabled"
        static let floatingTranscriptStyle = "floatingTranscriptStyle"
        static let hasPointerWorked = "agentPointerWorked"
    }

    enum Defaults {
        static let provider: AgentProvider = .anthropic
        static let promptProfile: PromptProfile = .detailed
        static let anthropicModel = "claude-sonnet-5-6"
        static let openaiModel = "gpt-6.2-sol"
        static let agentMaxSteps = 30
        static let agentMaxTokens = 16000
        static let effort: EffortSetting = .low
        static let isFastModeEnabled = false
        static let isVoiceCallEnabled = false
        static let isFloatingTranscriptEnabled = false
        static let floatingTranscriptStyle: FloatingTranscriptStyle = .currentStep
    }

    static var provider: AgentProvider {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.provider) as? String,
           let provider = AgentProvider(rawValue: value)
        {
            provider
        } else {
            Defaults.provider
        }
    }

    static var promptProfile: PromptProfile {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.promptProfile) as? String,
           let profile = PromptProfile(rawValue: value)
        {
            profile
        } else {
            Defaults.promptProfile
        }
    }

    static var anthropicModel: String {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.anthropicModel) as? String {
            value
        } else {
            Defaults.anthropicModel
        }
    }

    static var openaiModel: String {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.openaiModel) as? String {
            value
        } else {
            Defaults.openaiModel
        }
    }

    static var agentMaxSteps: Int {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.agentMaxSteps) as? Int {
            value
        } else {
            Defaults.agentMaxSteps
        }
    }

    static var agentMaxTokens: Int {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.agentMaxTokens) as? Int {
            value
        } else {
            Defaults.agentMaxTokens
        }
    }

    static var effort: EffortSetting {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.effort) as? String,
           let effort = EffortSetting(rawValue: value)
        {
            effort
        } else {
            Defaults.effort
        }
    }

    static var isFastModeEnabled: Bool {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.isFastModeEnabled) as? Bool {
            value
        } else {
            Defaults.isFastModeEnabled
        }
    }

    static var isVoiceCallEnabled: Bool {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.isVoiceCallEnabled) as? Bool {
            value
        } else {
            Defaults.isVoiceCallEnabled
        }
    }

    static var isFloatingTranscriptEnabled: Bool {
        if let value = UserDefaults.standard.value(forKey: UserDefaultsKey.isFloatingTranscriptEnabled) as? Bool {
            value
        } else {
            Defaults.isFloatingTranscriptEnabled
        }
    }

    static var floatingTranscriptStyle: FloatingTranscriptStyle {
        if let value = UserDefaults.standard.string(forKey: UserDefaultsKey.floatingTranscriptStyle),
           let style = FloatingTranscriptStyle(rawValue: value)
        {
            style
        } else {
            Defaults.floatingTranscriptStyle
        }
    }

    /// Anthropic rejects a fast request for any other model.
    static func supportsFastMode(anthropicModel: String) -> Bool {
        ["claude-fable-5-2", "claude-mythos-5-2", "claude-opus-5-5"].contains(anthropicModel)
    }

    /// Whether the test of AssistiveTouch has succeeded once.
    static var hasPointerWorked: Bool {
        get {
            UserDefaults.standard.bool(forKey: UserDefaultsKey.hasPointerWorked)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.hasPointerWorked)
        }
    }

    /// How many characters of the conversation the model gets word for word.
    static var conversationLength: Int {
        switch provider {
        case .anthropic, .openai: 12000
        // The on-device model has a small context.
        case .foundationModel: 2000
        }
    }
}

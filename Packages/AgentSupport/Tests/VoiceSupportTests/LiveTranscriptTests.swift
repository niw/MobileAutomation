//
//  LiveTranscriptTests.swift
//  VoiceSupportTests
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Testing
import VoiceSupport

struct LiveTranscriptTests {
    private func fragment(
        _ speaker: LiveSpeaker,
        _ text: String,
        _ range: ClosedRange<Double>
    ) -> LiveTranscriptFragment {
        LiveTranscriptFragment(
            speaker: speaker,
            text: text,
            start: range.lowerBound,
            end: range.upperBound
        )
    }

    private func texts(of fragments: [LiveTranscriptFragment]) -> [String] {
        var transcript = LiveTranscript()
        for fragment in fragments {
            transcript.append(fragment)
        }
        return transcript.utterances.map(\.text)
    }

    @Test
    func `joins fragments of one speaker`() {
        #expect(texts(of: [
            fragment(.user, "Open", 0 ... 300),
            fragment(.user, " Settings", 400 ... 900),
        ]) == ["Open Settings"])
    }

    @Test
    func `starts new utterance after pause`() {
        #expect(texts(of: [
            fragment(.user, "Open Settings", 0 ... 900),
            fragment(.user, "Thanks", 3000 ... 3300),
        ]) == ["Open Settings", "Thanks"])
    }

    @Test
    func `starts new utterance after reply`() {
        #expect(texts(of: [
            fragment(.user, "Hi", 0 ... 300),
            fragment(.assistant, "Hello", 500 ... 900),
            fragment(.user, "Open Settings", 1100 ... 1800),
        ]) == ["Hi", "Hello", "Open Settings"])
    }

    @Test
    func `keeps utterance together while other side overlaps`() {
        #expect(texts(of: [
            fragment(.user, "Open the", 0 ... 1000),
            fragment(.assistant, "Mm-hmm", 800 ... 1100),
            fragment(.user, " Settings app", 1100 ... 1800),
        ]) == ["Open the Settings app", "Mm-hmm"])
    }

    @Test
    func `takes each request once`() {
        var transcript = LiveTranscript()
        transcript.append(fragment(.user, "Open", 0 ... 300))
        transcript.append(fragment(.assistant, "Sure", 400 ... 600))
        transcript.append(fragment(.user, " Settings", 350 ... 900))
        transcript.append(fragment(.user, "Now close it", 5000 ... 5900))

        #expect(transcript.takeRequest(until: 1000) == "Open Settings")
        #expect(transcript.takeRequest(until: 1000) == nil)
        #expect(transcript.takeRequest(until: 6000) == "Now close it")
    }

    @Test
    func `takes late speech in order`() {
        var transcript = LiveTranscript()
        transcript.append(fragment(.user, " delete it", 400 ... 900))
        transcript.append(fragment(.user, "Don't", 0 ... 300))
        #expect(transcript.takeRequest(until: 1000) == "Don't delete it")

        transcript.append(fragment(.user, " yet", 950 ... 1000))
        #expect(transcript.takeRequest(until: 1000) == "yet")
    }

    @Test
    func `takes no request without user speech`() {
        var transcript = LiveTranscript()
        transcript.append(fragment(.assistant, "Hello", 0 ... 300))
        transcript.append(fragment(.user, " ", 400 ... 500))
        #expect(transcript.takeRequest(until: 1000) == nil)
    }

    @Test
    func `keeps newest conversation`() {
        var transcript = LiveTranscript()
        transcript.append(fragment(.user, "Hi", 0 ... 300))
        transcript.append(fragment(.assistant, " Hello", 500 ... 900))
        #expect(transcript.conversation(maxLength: 100) == "User: Hi\nAssistant: Hello")
        #expect(transcript.conversation(maxLength: 5) == "Hello")
    }
}

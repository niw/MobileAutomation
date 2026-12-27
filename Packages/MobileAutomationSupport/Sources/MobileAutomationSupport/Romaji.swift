//
//  Romaji.swift
//  MobileAutomationSupport
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// Converts kana into the keys that produce them with a Japanese keyboard.
public enum Romaji {
    public struct UnsupportedCharactersError: Error {
        public var characters: String
    }

    private static let table: [Character: String] = [
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "si", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "ti", "つ": "tu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "hu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "を": "wo",
        // A single `n` depends on the next key.
        "ん": "nn",
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "zi", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "di", "づ": "du", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        "ゔ": "vu",
        "ぁ": "xa", "ぃ": "xi", "ぅ": "xu", "ぇ": "xe", "ぉ": "xo",
        "ゃ": "xya", "ゅ": "xyu", "ょ": "xyo", "っ": "xtu", "ゎ": "xwa",
        "ー": "-", "、": ",", "。": ".",
    ]

    private static let yoon: [Character: String] = ["ゃ": "ya", "ゅ": "yu", "ょ": "yo"]

    /// Takes hiragana, katakana, `ー、。`, digits, spaces and newlines.
    public static func romaji(for text: String) throws -> String {
        let characters = text.precomposedStringWithCanonicalMapping.map(hiragana)
        let unsupported = characters.filter { table[$0] == nil && !isTypedAsIs($0) }
        guard unsupported.isEmpty else {
            throw UnsupportedCharactersError(characters: String(unsupported))
        }

        // Goes backward, because っ depends on what follows it.
        var romaji = ""
        var index = characters.endIndex
        while index > characters.startIndex {
            index -= 1
            let character = characters[index]
            if character == "っ", let next = romaji.first, "bcdfghjkmprstvwyz".contains(next) {
                romaji = "\(next)\(romaji)"
            } else if let ending = yoon[character], index > characters.startIndex,
                      let base = table[characters[index - 1]],
                      base.count == 2, base.hasSuffix("i"), !base.hasPrefix("x")
            {
                index -= 1
                romaji = "\(base.dropLast())\(ending)\(romaji)"
            } else {
                romaji = "\(table[character] ?? String(character))\(romaji)"
            }
        }
        return romaji
    }

    private static func isTypedAsIs(_ character: Character) -> Bool {
        ("0" ... "9").contains(character) || character == " " || character == "\n"
    }

    private static func hiragana(_ character: Character) -> Character {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
              (0x30A1 ... 0x30F4).contains(scalar.value),
              let hiragana = Unicode.Scalar(scalar.value - 0x60)
        else {
            return character
        }
        return Character(hiragana)
    }
}

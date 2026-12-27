//
//  RomajiTests.swift
//  MobileAutomationSupport
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import MobileAutomationSupport
import Testing

struct RomajiTests {
    @Test(arguments: [
        ("らんたん", "ranntann"),
        ("こんにちは", "konnnitiha"),
        ("きんようび", "kinnyoubi"),
        ("れんあい", "rennai"),
        ("とうきょう", "toukyou"),
        ("おもちゃ", "omotya"),
        ("じゃあ", "zyaa"),
        ("がっこう", "gakkou"),
        ("まっちゃ", "mattya"),
        ("ざっし", "zassi"),
        ("あっ", "axtu"),
        ("あっあ", "axtua"),
        ("いゃ", "ixya"),
        ("ラーメン", "ra-menn"),
        ("ファイル", "huxairu"),
        ("ヴァ", "vuxa"),
        ("か\u{3099}", "ga"),
        ("はい、2にん。", "hai,2ninn."),
        ("てんき \n", "tennki \n"),
        ("", ""),
    ])
    func `converts kana`(kana: String, romaji: String) throws {
        #expect(try Romaji.romaji(for: kana) == romaji)
    }

    @Test
    func `reports unsupported characters`() {
        let error = #expect(throws: Romaji.UnsupportedCharactersError.self) {
            try Romaji.romaji(for: "東京のTVは")
        }
        #expect(error?.characters == "東京TV")
    }

    @Test
    func `produces only keys that can be typed`() throws {
        let kana = (0x3041 ... 0x3094).compactMap(Unicode.Scalar.init).map(Character.init)
            .filter { !"ゐゑ".contains($0) }
        let romaji = try Romaji.romaji(for: String(kana) + "ー、。")
        #expect(romaji.allSatisfy(Client.canType))
    }
}

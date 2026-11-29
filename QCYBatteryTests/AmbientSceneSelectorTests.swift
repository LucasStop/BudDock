import XCTest
@testable import QCYBattery

final class AmbientSceneSelectorTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func selector(cooldown: Int = 10, sensitivity: Int = 2) -> AmbientSceneSelector {
        var settings = AmbientNoiseSettings.default
        settings.cooldownSeconds = cooldown
        settings.sensitivity = sensitivity
        return AmbientSceneSelector(settings: settings)
    }

    func testFirstSampleClassifiesImmediately() {
        var picker = selector()
        XCTAssertEqual(picker.ingest(level: -70, now: start), .quiet)
        XCTAssertEqual(picker.band, .quiet)
    }

    func testBoundariesWithDefaultSensitivity() {
        var quiet = selector(), moderate = selector(), loud = selector()
        XCTAssertEqual(quiet.ingest(level: -55, now: start), .quiet)
        XCTAssertEqual(moderate.ingest(level: -45, now: start), .moderate)
        XCTAssertEqual(loud.ingest(level: -25, now: start), .loud)
    }

    func testSameBandReturnsNil() {
        var picker = selector()
        _ = picker.ingest(level: -70, now: start)
        XCTAssertNil(picker.ingest(level: -68, now: start.addingTimeInterval(20)))
    }

    func testCooldownBlocksFastChangeAndAllowsAfter() {
        var picker = selector(cooldown: 10)
        _ = picker.ingest(level: -70, now: start)
        // Janela de 3 amostras: 3 leituras altas puxam a média para "alto".
        _ = picker.ingest(level: -20, now: start.addingTimeInterval(2))
        _ = picker.ingest(level: -20, now: start.addingTimeInterval(4))
        XCTAssertNil(picker.ingest(level: -20, now: start.addingTimeInterval(6)), "dentro do cooldown")
        XCTAssertEqual(picker.band, .quiet)
        XCTAssertEqual(picker.ingest(level: -20, now: start.addingTimeInterval(11)), .loud)
    }

    func testHysteresisKeepsBandNearThreshold() {
        var picker = selector(cooldown: 0)
        _ = picker.ingest(level: -30, now: start)           // acima de -35: alto
        XCTAssertEqual(picker.band, .loud)
        // -37 está abaixo do limite de subida (-35) mas dentro da histerese (4 dB): continua alto.
        for tick in 1...3 { XCTAssertNil(picker.ingest(level: -37, now: start.addingTimeInterval(Double(tick)))) }
        XCTAssertEqual(picker.band, .loud)
        // -45 já passa da histerese: desce para moderado.
        var last: AmbientBand?
        for tick in 4...9 { last = picker.ingest(level: -45, now: start.addingTimeInterval(Double(tick))) ?? last }
        XCTAssertEqual(picker.band, .moderate)
        XCTAssertEqual(last, .moderate)
    }

    func testSensitivityShiftsThresholds() {
        var low = selector(sensitivity: 1), high = selector(sensitivity: 3)
        // -48 dBFS: baixa sensibilidade exige mais ruído (silêncio); alta já vê moderado.
        XCTAssertEqual(low.ingest(level: -48, now: start), .quiet)
        XCTAssertEqual(high.ingest(level: -48, now: start), .moderate)
    }

    func testForgetReclassifiesWithoutCooldown() {
        var picker = selector(cooldown: 100)
        _ = picker.ingest(level: -70, now: start)
        picker.forget()
        XCTAssertNil(picker.band)
        XCTAssertEqual(picker.ingest(level: -20, now: start.addingTimeInterval(1)), .loud)
    }

    func testSettingsRoundTripAndTargets() throws {
        let data = try JSONEncoder().encode(AmbientNoiseSettings.default)
        let decoded = try JSONDecoder().decode(AmbientNoiseSettings.self, from: data)
        XCTAssertEqual(decoded, .default)
        XCTAssertEqual(decoded.target(for: .quiet).subMode, .indoor)
        XCTAssertEqual(decoded.target(for: .moderate).subMode, .commuting)
        XCTAssertEqual(decoded.target(for: .loud).level, 3)
        XCTAssertFalse(decoded.enabled)
    }
}

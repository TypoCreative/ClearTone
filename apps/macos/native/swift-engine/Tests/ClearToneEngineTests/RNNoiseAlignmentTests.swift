import CRNNoise
import XCTest
@testable import ClearToneEngine

final class RNNoiseAlignmentTests: XCTestCase {
    func testImpulsePeakMatchesVendoredModelAndMixedOutput() throws {
        let state = try XCTUnwrap(rnnoise_create(nil))
        defer { rnnoise_destroy(state) }

        let frameSize = Int(rnnoise_get_frame_size())
        let impulseIndex = 200
        var mixer = RNNoiseMixer()
        var wet = [Float]()
        var mixed = [Float]()
        var output = [Float](repeating: 0, count: frameSize)
        for frame in 0..<5 {
            var input = [Float](repeating: 0, count: frameSize)
            if frame == 0 { input[impulseIndex] = 16_384 }
            _ = rnnoise_process_frame(state, &output, &input)
            wet.append(contentsOf: output)
            _ = mixer.mix(currentPCM: input, output: &output, strength: 0.5, measure: false)
            mixed.append(contentsOf: output)
        }

        let peak = try XCTUnwrap(wet.indices.max { abs(wet[$0]) < abs(wet[$1]) })
        XCTAssertGreaterThan(abs(wet[peak]), 0)
        XCTAssertEqual(peak - impulseIndex, 960)
        XCTAssertEqual(peak - impulseIndex, RNNoiseMixer.delayFrames * frameSize)
        XCTAssertEqual(mixed.indices.max { abs(mixed[$0]) < abs(mixed[$1]) }, peak)
        XCTAssertEqual(mixed[impulseIndex], 0)
        XCTAssertEqual(mixed[peak], 0.25 + 0.5 * wet[peak] / 32_768, accuracy: 0.00001)
    }

    func testStrengthChangesPreserveAlignmentAndReduction() throws {
        var mixer = RNNoiseMixer()
        func frame(_ amplitude: Float) -> [Float] {
            [Float](repeating: amplitude * 32_768, count: RNNoiseMixer.frameSize)
        }
        for amplitude in [Float(0.25), 0.5] {
            var output = frame(0.1)
            XCTAssertNil(mixer.mix(currentPCM: frame(amplitude), output: &output, strength: 1, measure: true))
            XCTAssertTrue(output.allSatisfy { $0 == 0 })
        }

        // Each new input differs from the dry frame that belongs to this output.
        var output = frame(0.125)
        let half = try XCTUnwrap(mixer.mix(currentPCM: frame(0.75), output: &output, strength: 0.5, measure: true))
        XCTAssertEqual(half.inputRMS, 0.25)
        XCTAssertEqual(half.reduction, 25)
        XCTAssertTrue(output.allSatisfy { $0 == 0.1875 })

        output = frame(0.25)
        let dry = try XCTUnwrap(mixer.mix(currentPCM: frame(0), output: &output, strength: 0, measure: true))
        XCTAssertEqual(dry.inputRMS, 0.5)
        XCTAssertEqual(dry.reduction, 0)
        XCTAssertTrue(output.allSatisfy { $0 == 0.5 })

        output = frame(0.375)
        let wet = try XCTUnwrap(mixer.mix(currentPCM: frame(0), output: &output, strength: 1, measure: true))
        XCTAssertEqual(wet.inputRMS, 0.75)
        XCTAssertEqual(wet.reduction, 50)
        XCTAssertTrue(output.allSatisfy { $0 == 0.375 })
    }

    func testRapidRestartDiscardsModelAndDryHistory() {
        let publisher = EngineStatePublisher()
        let processor = RNNoiseProcessor(publisher: publisher, virtualOutput: VirtualMicrophoneOutput())
        let count = (RNNoiseMixer.delayFrames + 1) * RNNoiseMixer.frameSize
        processor.start(strength: 0.5)
        processor.feedSamples([Float](repeating: 0.8, count: count), capturedAtNanoseconds: DispatchTime.now().uptimeNanoseconds)
        processor.stop()
        processor.start(strength: 0.5)
        defer { processor.stop() }
        XCTAssertNil(publisher.snapshot.liveAudioMetrics)

        let reading = expectation(description: "First aligned reading after restart")
        publisher.onSnapshot = { snapshot in
            guard let metrics = snapshot.liveAudioMetrics else { return }
            XCTAssertEqual(metrics.framesProcessed, count)
            XCTAssertEqual(metrics.inputRms, 0)
            XCTAssertEqual(metrics.outputRms, 0)
            XCTAssertEqual(metrics.noiseReductionPercent, 0)
            reading.fulfill()
        }
        processor.feedSamples([Float](repeating: 0, count: count), capturedAtNanoseconds: DispatchTime.now().uptimeNanoseconds)
        wait(for: [reading], timeout: 2)
    }

    func testLatencyIncludesModelAndOutputQueueExactlyOnce() {
        XCTAssertEqual(RNNoiseMixer.estimatedLatencyMs(capturedAt: 0, processedAt: 2_500_000, queueDepth: 3), 52.5)
        XCTAssertEqual(RNNoiseMixer.estimatedLatencyMs(capturedAt: 2_500_000, processedAt: 0, queueDepth: 0), 20)
    }
}

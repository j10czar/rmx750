import AVFoundation
import ScreenCaptureKit
import Station

final class Capture: NSObject, SCStreamOutput, SCStreamDelegate,
  AVCaptureAudioDataOutputSampleBufferDelegate
{
  private let queue = DispatchQueue(label: "tempo.analysis", qos: .userInitiated)
  private var stream: SCStream?
  private var session: AVCaptureSession?
  private var tracker: Tracker?
  private var rate = 0.0
  var update: ((String, Double) -> Void)?
  private var stopped = false
  func stop() {
    stopped = true
    stream?.stopCapture(completionHandler: nil)
    stream = nil
    if let s = session { queue.async { s.stopRunning() } }
    session = nil
  }
  func start(input: AVCaptureDevice?) {
    if let input {
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
        DispatchQueue.main.async {
          guard let self, !self.stopped else { return }
          guard allowed else {
            self.update?("DENIED", 0)
            return
          }
          let s = AVCaptureSession()
          let output = AVCaptureAudioDataOutput()
          guard let source = try? AVCaptureDeviceInput(device: input), s.canAddInput(source) else {
            self.update?("NO INPUT", 0)
            return
          }
          s.addInput(source)
          output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000,
          ]
          guard s.canAddOutput(output) else {
            self.update?("NO INPUT", 0)
            return
          }
          output.setSampleBufferDelegate(self, queue: self.queue)
          s.addOutput(output)
          self.session = s
          self.queue.async { s.startRunning() }
        }
      }
      return
    }
    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          true, onScreenWindowsOnly: true)
        guard !stopped, let display = content.displays.first else { return }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.channelCount = 1
        config.sampleRate = 48000
        config.width = 2
        config.height = 2
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        stream = s
        try await s.startCapture()
      } catch { update?("DENIED / ERR", 0) }
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) { report("STOPPED", 0) }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    if type == .audio { analyze(sampleBuffer) }
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) { analyze(sampleBuffer) }
  private func report(_ label: String, _ bpm: Double) {
    DispatchQueue.main.async { [weak self] in self?.update?(label, bpm) }
  }
  private func analyze(_ sample: CMSampleBuffer) {
    guard let desc = sample.formatDescription,
      let f = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
      f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32, f.mSampleRate >= 8000
    else { return }
    if f.mSampleRate != rate {
      rate = f.mSampleRate
      tracker = Tracker(rate)
    }
    try? sample.withAudioBufferList { buffers, _ in
      guard let b = buffers.first, let data = b.mData else { return }
      let samples = UnsafeBufferPointer(
        start: data.assumingMemoryBound(to: Float.self), count: Int(b.mDataByteSize) / 4)
      tracker?.push(samples, stride: max(1, Int(b.mNumberChannels))) { bpm, sound in
        report(bpm > 0 ? "LOCKED" : sound ? "SCANNING" : "NO AUDIO", bpm)
      }
    }
  }
}

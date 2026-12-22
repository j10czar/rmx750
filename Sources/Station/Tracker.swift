import Foundation

// Reduce short windows to transient strengths, then score periods and their harmonics.
package final class Tracker {
  private var history: [Double] = []
  private var low = 0.0, energy = 0.0, bass = 0.0, previous = 0.0, baseline = 0.0, last = 0.0
  private var count = 0, windows = 0
  private let width: Int, alpha: Double, rate: Double
  package init(_ sampleRate: Double) {
    width = max(1, Int((sampleRate / 200).rounded()))
    rate = sampleRate / Double(width)
    alpha = 1 - exp(-2 * Double.pi * 160 / sampleRate)
  }
  package func push(
    _ buffer: UnsafeBufferPointer<Float>, stride step: Int = 1, report: (Double, Bool) -> Void
  ) {
    for i in stride(from: 0, to: buffer.count, by: step) {
      let x = Double(buffer[i])
      low += alpha * (x - low)
      energy += x * x
      bass += low * low
      count += 1
      if count < width { continue }
      let power = sqrt((bass + 0.09 * energy) / Double(width))
      count = 0
      energy = 0
      bass = 0
      let rise = max(0, power - previous)
      previous = power
      baseline += 0.03 * (rise - baseline)
      history.append(min(10, max(0, rise - 1.5 * baseline) / (0.00025 + baseline)))
      windows += 1
      if windows % 100 == 0 {
        if history.count > 1600 { history.removeFirst(history.count - 1600) }
        let active = history.suffix(300).contains { $0 > 2 }
        report(active && history.count >= 600 ? estimate() : 0, active)
      }
    }
  }
  private func estimate() -> Double {
    var corr = [0.0]
    for lag in 1...Int(ceil(rate * 3.2)) + 1 {
      var a = 0.0
      var b = 0.0
      var dot = 0.0
      for i in lag..<max(history.count, lag) {
        let x = history[i]
        let y = history[i - lag]
        a += x * x
        b += y * y
        dot += x * y
      }
      corr.append(dot / sqrt(0.001 + a * b))
    }
    func score(_ t: Double) -> Double { corr[Int(t.rounded())] }
    var best = 0.65
    var period = 0.0
    for i in 750...1800 {
      let t = 600 * rate / Double(i)
      let bias = Double(i - 1280) / 280
      let sum = score(t) + 0.7 * score(2 * t) + 0.55 * score(3 * t) + 0.45 * score(4 * t)
      let s = sum * (1 - 0.17 * score(t / 2) + 0.05 * exp(-bias * bias))
      if s > best {
        best = s
        period = t
      }
    }
    guard period > 0 else { return 0 }
    var total = 0.0
    var weight = 0.0
    for mult in 1...4 {
      let m = Double(mult)
      let j = Int((period * m).rounded())
      let l = corr[j - 1]
      let c = corr[j]
      let r = corr[j + 1]
      if c < 0.15 || l > c || r > c { continue }
      let delta = 0.5 * (r - l) / max(1e-12, 2 * c - l - r)
      total += (Double(j) + delta) * m * c
      weight += m * m * c
    }
    let result = 60 * rate / (weight > 0 ? total / weight : period)
    last = abs(last - result) < 1 ? 0.75 * last + 0.25 * result : result
    return min(180, max(75, (last * 10).rounded() / 10))
  }
}

#if DEBUG
  import AppKit
  import Station

  extension App {
    func checkUI() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [self] in
        let u = panel.unit
        print("Output frames", u.audio.frames, "local samples", u.audio.local.count)
        precondition(u.audio.frames > 0)
        for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
          precondition(window.standardWindowButton(kind)?.isEnabled == true)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("RMX750-views")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        u.bindings = Bindings()
        for pane: Pane in [.none, .controller, .keys, .map, .none] {
          panel.compact = pane == .none && panel.compact == false && u.pane == .map
          u.pane = pane
          layout()
          window.displayIfNeeded()
          let r = panel.bounds
          let bitmap = panel.bitmapImageRepForCachingDisplay(in: r)!
          panel.cacheDisplay(in: r, to: bitmap)
          let url = dir.appendingPathComponent("\(pane)-\(panel.compact).png")
          try! bitmap.representation(using: .png, properties: [:])!.write(to: url)
          print(url.path)
          precondition(!panel.zones.contains { $0.1 == .tool("output") })
          if pane == .controller {
            for i in 0..<8 {
              precondition(panel.zones.contains { $0.1 == .knob(i) && $0.0.minX > 392 })
              precondition(panel.zones.contains { $0.1 == .pad(i) && $0.0.minX > 392 })
            }
          }
        }
        func key(_ code: UInt16, _ name: String, _ down: Bool) {
          let event = NSEvent.keyEvent(
            with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: now(),
            windowNumber: window.windowNumber, context: nil, characters: name,
            charactersIgnoringModifiers: name, isARepeat: false, keyCode: code)!
          window.sendEvent(event)
        }
        key(18, "1", true)
        key(19, "2", true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          key(18, "1", false)
          let first = u.state.values[7]
          let second = u.state.values[6]
          precondition(first > 0.4 && second > 0.02)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            key(19, "2", false)
            precondition(first == u.state.values[7] && second < u.state.values[6])
            print("Two-key hold and independent release passed")
            NSApp.terminate(nil)
          }
        }
      }
    }
  }
#endif

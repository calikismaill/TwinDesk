// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// The volume buttons as two keys while Voice typing is open (remote.js voiceSwitch): up is the
// previous window on the computer, down the next. iOS has no event for them, so the audio session's
// output volume is watched (KVO), and a hidden MPVolumeView's slider puts it back where it was after
// each press: the system's volume HUD stays away, the phone's own volume doesn't move, and a press
// at the very top or bottom still counts. Stopped, the volume is as it was before.
import AVFoundation
import MediaPlayer
import UIKit

final class VolumeKeys: NSObject {
    static let shared = VolumeKeys()

    private var onPress: ((Int) -> Void)?
    private var watch: NSKeyValueObservation?
    private var volumeView: MPVolumeView?
    private var keepAlive: Timer?
    private var base: Float = 0.5 // where the volume is held; a change away from it is a press
    private var before: Float = 0.5 // the volume when started, put back on stop
    private var on = false

    /// Watches the buttons; `press` gets +1 for up, -1 for down (main thread).
    func start(_ press: @escaping (Int) -> Void) {
        onPress = press
        guard !on else { return }
        on = true
        let s = AVAudioSession.sharedInstance()
        // Nobody chose a category yet (no sound, no microphone): one that leaves other audio alone.
        if s.category == .soloAmbient { try? s.setCategory(.ambient, options: [.mixWithOthers]) }
        try? s.setActive(true)

        let v = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 40, height: 40))
        v.alpha = 0.01
        v.isUserInteractionEnabled = false
        keyWindow?.addSubview(v)
        volumeView = v

        before = s.outputVolume
        base = (0.1...0.9).contains(before) ? before : 0.5
        if base != before { setVolume(base) }

        watch = s.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let self, let now = change.newValue else { return }
            DispatchQueue.main.async { self.changed(now) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reactivate), name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reactivate), name: UIApplication.didBecomeActiveNotification, object: nil)
        // Dictation, the computer's sound or the microphone may switch the session off under us:
        // it's switched back on, as the volume isn't reported without an active session.
        keepAlive = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.reactivate() }
    }

    func stop() {
        guard on else { return }
        on = false
        onPress = nil
        watch?.invalidate(); watch = nil
        keepAlive?.invalidate(); keepAlive = nil
        NotificationCenter.default.removeObserver(self)
        if before != base { setVolume(before) }
        let v = volumeView
        volumeView = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { v?.removeFromSuperview() }
    }

    private func changed(_ now: Float) {
        guard on, abs(now - base) > 0.001 else { return } // our own putting back
        onPress?(now > base ? 1 : -1)
        setVolume(base)
    }

    @objc private func reactivate() {
        guard on else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func setVolume(_ value: Float) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let slider = self?.volumeView?.subviews.compactMap({ $0 as? UISlider }).first else { return }
            slider.setValue(value, animated: false)
            slider.sendActions(for: .valueChanged)
        }
    }

    private var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
    }
}

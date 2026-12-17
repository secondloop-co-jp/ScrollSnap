import AppKit
import ScreenCaptureKit

// The user chooses the display with Apple's own picker for this capture only.
// Never recreate the returned filter: it carries the user's single-session grant.
final class DisplayConsent: NSObject, SCContentSharingPickerObserver {
    enum Outcome { case selected(SCContentFilter), cancelled, failed(String) }
    private var reply: ((Outcome)->Void)?
    func present(_ receive:@escaping (Outcome)->Void) {
        reply = receive
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleDisplay]
        config.allowsChangingSelectedContent = false
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        picker.present(using:.display)
    }
    func end() {
        reply = nil
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
    }
    private func deliver(_ outcome:Outcome) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let receive = self.reply else { return }
            self.reply = nil
            receive(outcome)
        }
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        deliver(.cancelled)
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?) {
        deliver(.selected(filter))
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error) {
        deliver(.failed(error.localizedDescription))
    }
    static func screen(for filter:SCContentFilter) -> NSScreen? {
        guard filter.style == .display else { return nil }
        if #available(macOS 15.2,*), let id = filter.includedDisplays.first?.displayID {
            return NSScreen.screens.first { Region(screen:$0,box:$0.frame).displayID == id }
        }
        if NSScreen.screens.count == 1 { return NSScreen.screens.first }
        let matches = NSScreen.screens.filter { screen in
            CGDisplayBounds(Region(screen:screen,box:screen.frame).displayID) == filter.contentRect
        }
        return matches.count == 1 ? matches.first : nil
    }
}

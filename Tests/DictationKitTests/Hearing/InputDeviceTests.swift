import Testing
@testable import DictationKit

@Suite struct InputDeviceTests {
    private let mac = InputDevice(id: 1, uid: "mac", name: "MacBook Pro Microphone", isBuiltIn: true)
    private let headset = InputDevice(id: 2, uid: "headset", name: "Headset", isBluetooth: true, isStandard: true)
    private let desk = InputDevice(id: 3, uid: "desk", name: "Desk Microphone", isStandard: true)

    @Test func listensWithTheMacWhenAHeadsetIsOn() {
        #expect(InputDevice.pick(from: [headset, mac], chosen: nil, isLidClosed: false) == mac)
        // The microphone of the Mac hears nothing then.
        #expect(InputDevice.pick(from: [headset, mac], chosen: nil, isLidClosed: true) == headset)
        // A Mac mini has none.
        #expect(InputDevice.pick(from: [headset], chosen: nil, isLidClosed: false) == headset)
    }

    /// macOS goes on naming the one in the lid as the usual one.
    @Test func looksForAnotherOneWhenTheLidIsClosed() {
        var mac = mac, desk = desk
        (mac.isStandard, desk.isStandard) = (true, false)
        let phone = InputDevice(id: 4, uid: "phone", name: "iPhone Microphone", isLent: true)
        #expect(InputDevice.pick(from: [phone, mac, desk], chosen: nil, isLidClosed: true) == desk)
        #expect(InputDevice.pick(from: [phone, mac, desk], chosen: nil, isLidClosed: false) == mac)
        // The phone would light up, so only for somebody who wants that. Otherwise it stays with the Mac, until the lid opens.
        #expect(InputDevice.pick(from: [phone, mac], chosen: nil, isLidClosed: true) == mac)
        #expect(InputDevice.pick(from: [phone, mac], chosen: "phone", isLidClosed: true) == phone)
        #expect(InputDevice.pick(from: [mac, desk], chosen: "mac", isLidClosed: true) == desk)
    }

    @Test func leavesEverythingElseAsItIs() {
        #expect(InputDevice.pick(from: [desk, mac], chosen: nil, isLidClosed: false) == desk)
        #expect(InputDevice.pick(from: [headset, mac], chosen: "headset", isLidClosed: false) == headset)
        // What was chosen is not connected.
        #expect(InputDevice.pick(from: [desk, mac], chosen: "headset", isLidClosed: false) == desk)
        #expect(InputDevice.pick(from: [], chosen: nil, isLidClosed: false) == nil)
    }
}

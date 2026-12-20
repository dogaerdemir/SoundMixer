//
//  PropertyObserver.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import CoreAudio
import Foundation

final class PropertyObserver: @unchecked Sendable {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let queue: DispatchQueue
    private let listener: AudioObjectPropertyListenerBlock
    private var isRegistered = false

    init(object: AudioObjectID, address: AudioObjectPropertyAddress, queue: DispatchQueue, handler: @escaping @Sendable () -> Void) {
        self.object = object
        self.address = address
        self.queue = queue
        listener = { _, _ in handler() }
        isRegistered = AudioObjectAddPropertyListenerBlock(object, &self.address, queue, listener) == noErr
    }

    func invalidate() {
        guard isRegistered else { return }
        isRegistered = false
        AudioObjectRemovePropertyListenerBlock(object, &address, queue, listener)
    }

    deinit {
        invalidate()
    }
}

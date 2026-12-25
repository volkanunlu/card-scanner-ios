# Card Scanner for iOS

Reads payment card numbers with the camera: printed, on a screen, or embossed, also when the paint on the raised digits has worn off.

Everything runs on the device. It uses Apple's Vision for text and a small model of 80 KB for raised digits. There are no other dependencies.

The Android version is [card-scanner-android](https://github.com/volkanunlu/card-scanner-android). Both use the same model and the same method for raised digits.

## Use

Add the package in Xcode, set `NSCameraUsageDescription` in your Info.plist, then:

```swift
import CardScanner

CardScanner(onError: { error in /* the camera cannot be used */ }) { card in
    print(card)             // CardNumber(Visa, ending in 4242)
    field = card.formatted  // 4242 4242 4242 4242
}
```

`CardScanner` is a SwiftUI view. It asks for the camera permission and calls back once. It needs iOS 16 and portrait.

For a photo, call `CardImageReader().read(cgImage)` away from the main thread. It does not read raised digits without paint, because they need several camera frames.

## Good to know

- Let the user check the number. No scanner is always right.
- `CardNumber` hides all but the last four digits when it is printed or logged. `digits` and `formatted` are the full number, so handle them with care.
- The library does not store or send images or numbers.
- Raised digits without paint are read only when the card has 16 digits in one line, in four groups.
- `onFrame` tells you why a card is not read. It never contains digits.

## Develop

```bash
swift test -c release -Xswiftc -enable-testing
```

Open `Sample/Sample.xcodeproj` to try it. The simulator has no camera, so choose a photo there. All numbers in the tests are public test numbers of payment providers.

## License

Apache 2.0

/// Where text runs to in the image. Some cards print the number across the short side, so it is sideways in the frame.
public enum TextDirection: Sendable {
    case right, down, left, up

    /// The direction from the start of a text to its end. The top of the image is 0.
    public init(dx: Double, dy: Double) {
        if abs(dx) >= abs(dy) { self = dx >= 0 ? .right : .left } else { self = dy > 0 ? .down : .up }
    }

    /// Turns the box so that its text runs to the right, in an image of the given size.
    public func straighten(_ box: TextBox, width: Int, height: Int) -> TextBox {
        switch self {
        case .right: return box
        case .down: return TextBox(text: box.text, left: box.top, top: width - box.right, right: box.bottom, bottom: width - box.left)
        case .left:
            return TextBox(text: box.text, left: width - box.right, top: height - box.bottom, right: width - box.left, bottom: height - box.top)
        case .up: return TextBox(text: box.text, left: height - box.bottom, top: box.left, right: height - box.top, bottom: box.right)
        }
    }
}

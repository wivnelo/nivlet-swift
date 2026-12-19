import CoreGraphics

enum WindowAction: String, CaseIterable {
    case left, right, top, bottom, maximize, restore
    case topLeft, topRight, bottomLeft, bottomRight, center
    case leftThird, middleThird, rightThird, leftTwoThirds, rightTwoThirds
    case grid1, grid2, grid3, grid4, grid5, grid6, grid7, grid8, grid9
    case grow, shrink, screenLeft, screenRight
}

enum WindowLayout {
    private static let units: [WindowAction: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
        .left: (0, 0, 0.5, 1), .right: (0.5, 0, 0.5, 1), .top: (0, 0, 1, 0.5), .bottom: (0, 0.5, 1, 0.5), .maximize: (0, 0, 1, 1),
        .topLeft: (0, 0, 0.5, 0.5), .topRight: (0.5, 0, 0.5, 0.5), .bottomLeft: (0, 0.5, 0.5, 0.5), .bottomRight: (0.5, 0.5, 0.5, 0.5),
        .center: (0.25, 0.25, 0.5, 0.5),
    ]
    private static let thirds: [WindowAction: (CGFloat, CGFloat)] = [
        .leftThird: (0, 1), .middleThird: (1, 1), .rightThird: (2, 1), .leftTwoThirds: (0, 2), .rightTwoThirds: (1, 2),
    ]
    private static let grid: [WindowAction] = [.grid1, .grid2, .grid3, .grid4, .grid5, .grid6, .grid7, .grid8, .grid9]
    private static let resizeStep: CGFloat = 40

    static func frame(for action: WindowAction, in bounds: CGRect, current: CGRect?) -> CGRect? {
        if let unit = units[action] {
            return CGRect(x: bounds.minX + bounds.width * unit.0, y: bounds.minY + bounds.height * unit.1,
                          width: bounds.width * unit.2, height: bounds.height * unit.3)
        }
        if let third = thirds[action] {
            if bounds.height > bounds.width {
                return CGRect(x: bounds.minX, y: bounds.minY + bounds.height * third.0 / 3, width: bounds.width, height: bounds.height * third.1 / 3)
            }
            return CGRect(x: bounds.minX + bounds.width * third.0 / 3, y: bounds.minY, width: bounds.width * third.1 / 3, height: bounds.height)
        }
        if let cell = grid.firstIndex(of: action) {
            return CGRect(x: bounds.minX + bounds.width * CGFloat(cell % 3) / 3, y: bounds.minY + bounds.height * CGFloat(cell / 3) / 3,
                          width: bounds.width / 3, height: bounds.height / 3)
        }
        if action == .grow || action == .shrink, let current {
            let delta = action == .grow ? resizeStep : -resizeStep
            let width = max(1, current.width + delta), height = max(1, current.height + delta)
            return fit(CGRect(x: current.minX + (current.width - width) / 2, y: current.minY + (current.height - height) / 2, width: width, height: height), in: bounds)
        }
        return nil
    }

    static func fit(_ frame: CGRect, in bounds: CGRect) -> CGRect {
        let width = min(max(frame.width, 1), bounds.width), height = min(max(frame.height, 1), bounds.height)
        return CGRect(x: max(bounds.minX, min(frame.minX, bounds.maxX - width)), y: max(bounds.minY, min(frame.minY, bounds.maxY - height)),
                      width: width, height: height)
    }
}

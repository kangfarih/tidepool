import Foundation

public enum Treemap {
    /// Squarified layout: one rectangle per value, areas in proportion. `values` go largest first.
    public static func layout(_ values: [Double], in bounds: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return values.map { _ in .zero } }
        let scale = Double(bounds.width * bounds.height) / total
        let areas = values.map { max($0, 0) * scale }
        var out: [CGRect] = []
        var free = bounds
        var start = 0
        // The worst length-to-width ratio in a row laid along `side`.
        func worst(_ row: ArraySlice<Double>, _ side: Double) -> Double {
            let sum = row.reduce(0, +)
            guard let low = row.min(), let high = row.max(), low > 0, sum > 0 else { return .infinity }
            return max(side * side * high / (sum * sum), sum * sum / (side * side * low))
        }
        while start < areas.count {
            let side = Double(min(free.width, free.height))
            var end = start + 1
            while end < areas.count && worst(areas[start..<end + 1], side) <= worst(areas[start..<end], side) { end += 1 }
            let sum = areas[start..<end].reduce(0, +)
            let thickness = side > 0 ? sum / side : 0
            var offset = 0.0
            for area in areas[start..<end] {
                let length = thickness > 0 ? area / thickness : 0
                out.append(free.width >= free.height
                    ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness))
                offset += length
            }
            if free.width >= free.height {
                free = CGRect(x: free.minX + thickness, y: free.minY, width: max(free.width - thickness, 0), height: free.height)
            } else {
                free = CGRect(x: free.minX, y: free.minY + thickness, width: free.width, height: max(free.height - thickness, 0))
            }
            start = end
        }
        return out
    }
}

/// The paths not inside another of the paths, so a folder and something in it count once.
public func outermost(_ paths: [String]) -> [String] {
    let all = Set(paths)
    return paths.filter { path in
        var parent = (path as NSString).deletingLastPathComponent
        while parent.count > 1 {
            if all.contains(parent) { return false }
            parent = (parent as NSString).deletingLastPathComponent
        }
        return true
    }
}

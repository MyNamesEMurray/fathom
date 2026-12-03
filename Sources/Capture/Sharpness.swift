enum Sharpness {
    static func laplacianVariance(luma: UnsafeRawBufferPointer, width: Int, height: Int, rowBytes: Int, step: Int = 4) -> Double {
        guard width > 2 * step, height > 2 * step else { return 0 }
        var sum = 0.0, sumSquares = 0.0, count = 0.0
        var y = step
        while y < height - step {
            var x = step
            while x < width - step {
                let center = Int(luma[y * rowBytes + x])
                let neighbours = Int(luma[y * rowBytes + x - step]) + Int(luma[y * rowBytes + x + step])
                    + Int(luma[(y - step) * rowBytes + x]) + Int(luma[(y + step) * rowBytes + x])
                let value = Double(4 * center - neighbours)
                sum += value
                sumSquares += value * value
                count += 1
                x += step
            }
            y += step
        }
        let mean = sum / count
        return sumSquares / count - mean * mean
    }
}

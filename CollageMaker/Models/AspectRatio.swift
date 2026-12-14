//
//  AspectRatio.swift
//  CollageMaker
//

import Foundation

nonisolated enum AspectRatio: String, Codable, Sendable, CaseIterable, Identifiable {
    case ratio3x2 = "3:2"
    case ratio4x3 = "4:3"
    case ratio16x9 = "16:9"
    case ratio1x1 = "1:1"
    case ratio2x3 = "2:3"
    case ratio9x16 = "9:16"
    
    var id: String { rawValue }
    
    var widthRatio: CGFloat {
        switch self {
        case .ratio3x2: return 3
        case .ratio4x3: return 4
        case .ratio16x9: return 16
        case .ratio1x1: return 1
        case .ratio2x3: return 2
        case .ratio9x16: return 9
        }
    }
    
    var heightRatio: CGFloat {
        switch self {
        case .ratio3x2: return 2
        case .ratio4x3: return 3
        case .ratio16x9: return 9
        case .ratio1x1: return 1
        case .ratio2x3: return 3
        case .ratio9x16: return 16
        }
    }
    
    /// Returns the size for a given width
    func size(forWidth width: CGFloat) -> CGSize {
        let height = width * (heightRatio / widthRatio)
        return CGSize(width: width, height: height)
    }
    
    /// Returns the size for a given height
    func size(forHeight height: CGFloat) -> CGSize {
        let width = height * (widthRatio / heightRatio)
        return CGSize(width: width, height: height)
    }
    
    var isLandscape: Bool {
        widthRatio > heightRatio
    }
    
    var isPortrait: Bool {
        heightRatio > widthRatio
    }
    
    var isSquare: Bool {
        widthRatio == heightRatio
    }
}

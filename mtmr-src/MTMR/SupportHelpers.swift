//
//  SupportHelpers.swift
//  MTMR
//
//  Created by Anton Palgunov on 13/04/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import AppKit
import Foundation

extension String {
    func trim() -> String {
        return trimmingCharacters(in: NSCharacterSet.whitespaces)
    }

    func stripComments() -> String {
        var output = String()
        output.reserveCapacity(count)
        var i = startIndex
        var inString = false
        var escaped = false
        while i < endIndex {
            let ch = self[i]
            if inString {
                output.append(ch)
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
                i = index(after: i)
                continue
            }
            if ch == "\"" {
                inString = true
                output.append(ch)
                i = index(after: i)
                continue
            }
            if ch == "/" {
                let next = index(after: i)
                if next < endIndex, self[next] == "/" {
                    i = index(after: next)
                    while i < endIndex, self[i] != "\n", self[i] != "\r" {
                        i = index(after: i)
                    }
                    continue
                }
                if next < endIndex, self[next] == "*" {
                    i = index(after: next)
                    while i < endIndex {
                        let star = self[i]
                        let afterStar = index(after: i)
                        if star == "*", afterStar < endIndex, self[afterStar] == "/" {
                            i = index(after: afterStar)
                            break
                        }
                        i = afterStar
                    }
                    output.append(" ")
                    continue
                }
            }
            output.append(ch)
            i = index(after: i)
        }
        return output
    }

    var studioColor: NSColor? {
        guard hasPrefix("#"), [4,5,7,9].contains(utf8.count) else { return nil }
        return hexColor
    }

    var hexColor: NSColor? {
        let hex = hasPrefix("#") ? String(dropFirst()) : self
        guard hex.allSatisfy({ $0.isHexDigit }), let int = UInt32(hex,radix:16) else { return nil }
        let a, r, g, b: UInt32
        switch hex.count {
        case 3: // RGB (12-bit)
            (r, g, b, a) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17, 255)
        case 4:
            (r,g,b,a) = ((int >> 12)*17,(int >> 8 & 15)*17,(int >> 4 & 15)*17,(int & 15)*17)
        case 6: // RGB (24-bit)
            (r, g, b, a) = (int >> 16, int >> 8 & 0xFF, int & 0xFF, 255)
        case 8: // RGBA (32-bit)
            (r, g, b, a) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            return nil
        }
        return NSColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }
}

extension NSImage {
    func resize(maxSize: NSSize) -> NSImage {
        guard size.width > 0, size.height > 0, maxSize.width > 0, maxSize.height > 0,
              let image = cgImage(forProposedRect:nil, context:nil, hints:nil) else { return self }
        let scale = min(maxSize.width / size.width, maxSize.height / size.height)
        guard scale.isFinite else { return self }
        return NSImage(cgImage:image,size:NSSize(width:size.width * scale,height:size.height * scale))
    }
}

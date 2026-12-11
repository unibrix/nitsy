// Gives a file its own icon in Finder, the way Get Info's paste does: the image goes into the file's resource fork
// and the custom-icon flag is set. The .icns file itself is only read.
//
//   swift file-icon.swift ICON.icns TARGET

import AppKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fail("usage: swift file-icon.swift ICON.icns TARGET") }
guard let image = NSImage(contentsOfFile: arguments[1]) else { fail("could not read an image from \(arguments[1])") }
guard FileManager.default.fileExists(atPath: arguments[2]) else { fail("\(arguments[2]) not found") }
guard NSWorkspace.shared.setIcon(image, forFile: arguments[2], options: []) else {
    fail("Finder did not accept the icon for \(arguments[2])")
}

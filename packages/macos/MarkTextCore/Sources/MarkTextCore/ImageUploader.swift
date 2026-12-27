import Foundation

/// Uploads pictures with a program of the user's choice, and returns their new address.
public enum ImageUploader {
  public static func upload(_ image: URL, script: URL) async throws -> String {
    guard CommandLineTool.isExecutable(script) else { throw ToolError(message: String(localized: "“\(script.path)” isn’t an executable script.")) }
    let result = try await CommandLineTool.run(script, [image.path])
    let address = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard result.status == 0 else { throw ToolError(message: message(from: result, name: String(localized: "The script"))) }
    guard !address.isEmpty else { throw ToolError(message: String(localized: "The script didn’t print an address.")) }
    return address
  }

  public static func uploadWithPicGo(_ image: URL) async throws -> String {
    guard let program = await CommandLineTool.find("picgo") else { throw ToolError(message: String(localized: "PicGo-Core isn’t installed.")) }
    let result = try await CommandLineTool.run(program, ["u", image.path])
    guard result.status == 0 else { throw ToolError(message: message(from: result, name: "PicGo")) }
    guard let address = address(inPicGo: result.output + "\n" + result.errors) else {
      throw ToolError(message: String(localized: "PicGo didn’t return an address. \(String(result.output.suffix(300)))"))
    }
    return address
  }

  private static func message(from result: CommandLineTool.Output, name: String) -> String {
    let text = result.errors.trimmingCharacters(in: .whitespacesAndNewlines)
    return String(localized: "\(name) stopped with error \(result.status). \(String(text.suffix(300)))")
  }

  /// PicGo's versions and plugins report the address in different ways.
  static func address(inPicGo output: String) -> String? {
    let text = output.replacing(/\u{1B}\[[0-9;]*m/, with: "")
    for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
      if let reply = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], reply["success"] as? Bool == true {
        if let address = reply["imgUrl"] as? String ?? (reply["result"] as? [String])?.last ?? reply["url"] as? String { return address }
      }
      if let match = line.firstMatch(of: /(?i)(?:success|succeeded|uploaded)\s*:?\s*(https?:\/\/\S+)/) { return String(match.1) }
    }
    guard let mark = text.range(of: "[PicGo SUCCESS]:", options: .backwards) else { return nil }
    let address = text[mark.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    return address.hasPrefix("http://") || address.hasPrefix("https://") ? address.split(whereSeparator: \.isWhitespace).first.map(String.init) : nil
  }
}

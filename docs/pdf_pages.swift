// Used by docs/build_document.py on macOS. Prints, for every page of a PDF:
// page index (1-based) <TAB> first line of text <TAB> last line of text (the footer page number).
import PDFKit
guard CommandLine.arguments.count > 1, let pdf = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else { exit(1) }
for i in 0..<pdf.pageCount {
    let lines = (pdf.page(at: i)?.string ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    print("\(i + 1)\t\(lines.first ?? "")\t\(lines.last ?? "")")
}

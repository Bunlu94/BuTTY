import SwiftUI
import AppKit
import Combine

extension Color {
    static let ocean = Color(red:0.035,green:0.42,blue:0.42)
    static let jewel = Color(red:0.44,green:0.91,blue:0.79)
    static let chrome = Color(red:0.055,green:0.116,blue:0.158)
    static let sheetFill = Color(nsColor:.controlBackgroundColor)
}
struct LabeledInput<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    init(_ title:String,@ViewBuilder content:()->Content) {self.title=title; self.content=content()}
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
            content
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct Numeric:View {
    @Binding var value:Int
    var body:some View {
        TextField("",text:Binding(get:{value == 0 ? "" : String(value)},set:{s in
            if s.isEmpty {value=0} else if s.count<=7, let n=Int(s), n>=0 { value=n }
        })).monospacedDigit()
    }
}

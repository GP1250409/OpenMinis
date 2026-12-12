from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]/'src/ios/Views'
a=(root/'Chat/ChatInputBar.swift').read_text()
b=(root/'ContentView/Support/NagramGroupedListStyle.swift').read_text()
source='''import Foundation
class Base {
    var rangeCalls = 0, rectCalls = 0
    func scrollRangeToVisible(_ range:NSRange){ rangeCalls += 1 }
    func scrollRectToVisible(_ rect:CGRect, animated: Bool){ rectCalls += 1 }
}
class Demo: Base {
    var isScrollEnabled=true, isFirstResponder=true
    var selectedRange=NSRange(location:400,length:0)
    var markedTextRange:Int? = nil
    enum UIAccessibility { static let isVoiceOverRunning=false }
    struct RangeStub { let start=0 }
    var selectedTextRange:RangeStub? = RangeStub()
    func caretRect(for position:Int)->CGRect { CGRect(x:10,y:350,width:2,height:20) }
'''+a[a.index('    private var readingCaret:'):a.index('    var onPlaceholderWidthChange:')]+b[b.index('    static func rearRadius('):b.index('    static func refreshRearIfSettled(')]+'''
}
let d=Demo()
let r=d.caretRect(for:0)
d.beginManualReading()
d.scrollRangeToVisible(d.selectedRange)
d.scrollRectToVisible(r,animated:true)
precondition(d.rangeCalls==0 && d.rectCalls==0)
d.scrollRectToVisible(CGRect(x:0,y:40,width:30,height:20),animated:false)
precondition(d.rectCalls==1)
d.selectedRange.location=30; d.releaseChangedSelection()
d.scrollRangeToVisible(d.selectedRange);precondition(d.rangeCalls==1)
d.beginManualReading();d.endManualReading();d.scrollRectToVisible(r,animated:false);precondition(d.rectCalls==2)
d.markedTextRange=1;d.beginManualReading();d.scrollRangeToVisible(d.selectedRange);precondition(d.rangeCalls==2)
for w in [358.0,364.0,375.0] {
    let radius=Demo.rearRadius(width:390,rendered:w,window:390,top:18,frontTop:28,target:38)!
    precondition(abs(radius*w/390-38)<0.001)
}
for w in [100.0,390.0,410.0] {
    precondition(Demo.rearRadius(width:390,rendered:w,window:390,top:18,frontTop:28,target:38)==nil)
}
print("PASS: rear geometry, manual read, selection, editing, IME")
'''
with tempfile.TemporaryDirectory() as t:
    Path(t,'main.swift').write_text(source)
    subprocess.run(['swiftc','main.swift','-o','run'],cwd=t,check=True)
    subprocess.run([t+'/run'],cwd=t,check=True)

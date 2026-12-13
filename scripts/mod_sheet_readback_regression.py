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
precondition(Demo.shouldRetargetRearCornerAnimation(existingTo:nil,modelRadius:10.0,target:41.5)==true)
precondition(Demo.shouldRetargetRearCornerAnimation(existingTo:10.0,modelRadius:10.0,target:41.5)==true)
precondition(Demo.shouldRetargetRearCornerAnimation(existingTo:41.5,modelRadius:41.5,target:41.5)==false)
precondition(Demo.shouldRetargetRearCornerAnimation(existingTo:nil,modelRadius:41.5,target:41.5)==false)
let nonAdd = Demo.retargetRearCornerAnimationValues(isAdditive:false,existingFrom:47.33,existingTo:10.0,modelRadius:10.0,presentationRadius:47.33,target:41.5)!
precondition(abs(nonAdd.from - 47.33) < 0.001 && abs(nonAdd.to - 41.5) < 0.001)
let addBezel = Demo.retargetRearCornerAnimationValues(isAdditive:true,existingFrom:37.33,existingTo:0.0,modelRadius:10.0,presentationRadius:47.33,target:41.5)!
precondition(abs((41.5 + addBezel.from) - 47.33) < 0.001 && abs(addBezel.to) < 0.001)
precondition(Demo.retargetRearCornerAnimationValues(isAdditive:true,existingFrom:5.83,existingTo:0.0,modelRadius:41.5,presentationRadius:45.0,target:41.5) == nil)
let addZero = Demo.retargetRearCornerAnimationValues(isAdditive:true,existingFrom:-10.0,existingTo:0.0,modelRadius:10.0,presentationRadius:0.0,target:41.5)!
precondition(abs((41.5 + addZero.from) - 0.0) < 0.001 && abs(addZero.to) < 0.001)
precondition(Demo.patchedDismissalFromValue(existingFrom:10.0,original:10.0,applied:41.5)==41.5)
precondition(Demo.patchedDismissalFromValue(existingFrom:41.5,original:10.0,applied:41.5)==nil)
precondition(Demo.patchedDismissalFromValue(existingFrom:nil,original:10.0,applied:41.5)==nil)
let addDismiss = Demo.patchedDismissalFromValue(isAdditive:true,existingFrom:-37.33,modelRadius:47.33,original:10.0,applied:41.5)!
precondition(abs((47.33 + addDismiss) - 41.5) < 0.001)
precondition(Demo.patchedDismissalFromValue(isAdditive:true,existingFrom:-5.83,modelRadius:47.33,original:10.0,applied:41.5)==nil)
print("PASS: rear geometry, live additive/non-additive retargeting, dismissal patching, manual read, selection, editing, IME")
'''
assert 'NagramGroupedListStyler.beginRearPresentation(self)' in b
assert 'nagramGrouped_containerViewDidLayoutSubviews' in b
assert 'NagramGroupedListStyler.beginRearDismissal(self)' in b
assert 'NagramGroupedListStyler.finishRearDismissal(self, completed: completed)' in b
with tempfile.TemporaryDirectory() as t:
    Path(t,'main.swift').write_text(source)
    subprocess.run(['swiftc','main.swift','-o','run'],cwd=t,check=True)
    subprocess.run([t+'/run'],cwd=t,check=True)

from pathlib import Path
root=Path(__file__).resolve().parents[1]/'src/ios'
a=(root/'Views/Chat/AIChatView/AIChatView+MessagesArea.swift').read_text()
b=(root/'Agent/MessageList/CollectionViewMessageListV3/Coordinator/MessageListV3Coordinator+Bindings.swift').read_text()
for key,signal in [('up','Top'),('down','Bottom')]:
    assert f'JumpTouchProbe(direction: "{key}")' in a
    assert f'JumpTrace.send("{key}", vm: vm) {{ vm.forceScrollTo{signal}.send() }}' in a
    assert f'vm.forceScrollTo{signal}\n                .map {{ JumpTrace.id }}\n                .receive' in b
    assert f'traceJump(traceID, direction: "{key}")' in b
assert 'cancelsTouchesInView = false' in a and 'removeGestureRecognizer' in a
assert 'stage=settled' in b and 'stage=received' in b
print('JUMP_TRACE_SOURCE_OK')

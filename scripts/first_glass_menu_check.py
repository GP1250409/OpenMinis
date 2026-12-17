from pathlib import Path
v=Path(__file__).resolve().parents[1]/'src/ios/Views'
def read(p): return (v/(p+'.swift')).read_text()
for p in ['MountedFoldersSettingsView','SharedFoldersSettingsView']:
    assert 'MountDetailView(' in read('Settings/'+p)
assert 'FileBrowserView(' in read('Settings/MountDetailView')
for p,keys in [('Settings/MountedFoldersSettingsView',['model.isAtCapacity','NetworkMountStore.maxCount','network.waitingForProtectedData','showingPicker = true','showingNetworkEditor = true']),('Settings/EnvironmentVariablesView',['Pasteboard.string','showingImportFile = true','store.entries.isEmpty','showingExport = true']),('Rootfs/FileBrowserView',['viewModel.canGoBack','viewModel.networkLocation == nil','sortKeyRaw = key.rawValue','sortAscending.toggle()','foldersFirst.toggle()','showHidden.toggle()'])]:
    text=read(p)
    assert 'DirectGlassToolbarMenu' in text,p
    block=text.split('DirectGlassToolbarMenu',1)[1].split('} content:')[0]
    for k in keys: assert k in block,k
s=read('ContentView/Support/LiquidGlassPopoverMenu').split('struct DirectGlassToolbarMenu',1)[1].split('// MARK:',1)[0]
for key in ['#available(iOS 26','@AppStorage','LiquidGlassAnchorMenuButton','Menu(content: content, label: label)']: assert key in s,key
print('FIRST_GLASS_MENU_SOURCE_OK routes=4')

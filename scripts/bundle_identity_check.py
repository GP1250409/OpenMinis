#!/usr/bin/env python3
"""Fail-closed identity gate. No device/container/keychain operations."""
from pathlib import Path
import argparse,collections,json,plistlib,re,struct,zipfile
R=Path(__file__).resolve().parents[1]; I=R/'src/ios'; OLD='com.gonepaul.minismod'; NEW='com.minismod'; GROUP='group.'+NEW
TARGETS={'main':('MinisMod','', 'Minis.entitlements'),'widget':('AgentWidgetExtension','PlugIns/AgentWidgetExtension.appex/','AgentWidget/AgentWidget.entitlements'),'fp':('MinisFileProvider','PlugIns/MinisFileProvider.appex/','FileProvider/FileProvider.entitlements'),'share':('MinisShare','PlugIns/MinisShare.appex/','ShareExtension/ShareExtension.entitlements')}
IDS={'main':NEW,'widget':NEW+'.AgentWidget','fp':NEW+'.FileProvider','share':NEW+'.ShareExtension'}
def pl(p):return plistlib.loads(p.read_bytes())
def check_info(main,fp):
 assert main['BGTaskSchedulerPermittedIdentifiers']==[NEW+'.liveactivity-refresh',NEW+'.continued.*']
 assert fp['NSExtension']['NSExtensionFileProviderDocumentGroup']==GROUP
 assert [x['UTTypeIdentifier'] for x in main['UTExportedTypeDeclarations']]==[NEW+'.minisbak']
 assert OLD+'.minisbak' in [x['UTTypeIdentifier'] for x in main['UTImportedTypeDeclarations']]
 assert main['CFBundleURLTypes'][0]['CFBundleURLSchemes']==[NEW]
 schemes=[s for item in main['CFBundleURLTypes'] for s in item['CFBundleURLSchemes']]
 assert sorted(schemes)==sorted([NEW,'minismod','minismod-mcp']), 'unexpected public URL scheme'
def source():
 allowed=json.loads((R/'docs/bundleid-legacy-allowlist.json').read_text()); expected=collections.Counter((x['path'],x['line']) for x in allowed); actual=collections.Counter()
 for p in I.rglob('*'):
  if p.is_file() and p.suffix in {'.swift','.m','.plist','.entitlements','.pbxproj'}:
   for line in p.read_text().splitlines():
    if OLD in line:actual[(str(p.relative_to(R)),line.strip())]+=1
 assert actual==expected, 'unreviewed legacy source reference'
 bundle_ids=re.findall(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);',(I/'Minis.xcodeproj/project.pbxproj').read_text())
 assert collections.Counter(x for x in bundle_ids if x.startswith(NEW))==collections.Counter({v:3 for v in IDS.values()})
 project=(I/'Minis.xcodeproj/project.pbxproj').read_text()
 assert not any(x.startswith('com.openminis.app') for x in bundle_ids)
 seen=[]
 for block in project.split('isa = XCBuildConfiguration;')[1:]:
  block=block.split('\n\t\t};',1)[0]
  def field(key):
   match=re.search(r'^\s*'+key+r' = "?([^";]+)"?;',block,re.M)
   return match.group(1) if match else None
  bundle=field('PRODUCT_BUNDLE_IDENTIFIER')
  if bundle not in IDS.values():continue
  kind=next(k for k,v in IDS.items() if v==bundle)
  if kind=='main':
   # TrollFools matches /<executable>.app/<executable>, not bundle ID.
   assert field('PRODUCT_NAME')=='MinisMod', 'must not collide with Minis Bot'
   assert field('PRODUCT_MODULE_NAME')=='Minis', 'preserve Swift imports and bridging header'
  assert field('CODE_SIGN_ENTITLEMENTS')==TARGETS[kind][2],bundle
  assert field('MARKETING_VERSION')=='1.16' and field('IPHONEOS_DEPLOYMENT_TARGET')==('16.2' if kind=='widget' else '16.0'),bundle
  seen.append((bundle,field('name')))
 assert sorted(seen)==sorted((v,name) for v in IDS.values() for name in ['Debug','Release','Release-AppStore'])
 for file,required in {
  'Agent/Handoff/HandoffAudit.swift':'iCloud.'+NEW,
  'Agent/Handoff/HandoffStore.swift':NEW+'.handoff',
  'Agent/Network/NetworkSettings.swift':NEW+'.network.proxy',
  'Views/Settings/NetworkMountStore.swift':NEW+'.rclone',
  'Agent/Backup/Remote/RcloneRemoteStore.swift':NEW+'.rclone',
  'Shared/SharedContainerStore.swift':GROUP,
  'Agent/Sync/CloudSyncEngine.swift':'iCloud.'+NEW,
  'Agent/Sync/V2/ICloudSharedZoneTransport.swift':'iCloud.'+NEW,
  'Agent/Sync/ICloudBackupManager.swift':'iCloud.'+NEW,
  'ShareExtension/ShareViewController.swift':'minismod://share',
 }.items():
  text=(I/file).read_text()
  assert '"'+required+'"' in text and 'com.openminis.app' not in text and 'com.openminis.network.proxy' not in text,file
 app=(I/'MinisApp.swift').read_text()
 assert 'for d in domains where d.identifier == fileProviderDomain.identifier' in app and 'contains("com.openminis")' not in app
 assert pl(I/'Minis.entitlements')['com.apple.developer.kernel.extended-virtual-addressing'] is True
 for _,_,ent in TARGETS.values():
  e=pl(I/ent); assert e['com.apple.security.application-groups']==[GROUP]
  assert OLD not in str(e)
 check_info(pl(I/'Info.plist'),pl(I/'FileProvider/Info.plist'))
 for p in ['MinisApp.swift','FileProvider/AppGroupChangeWatcher.swift','Views/Rootfs/FileBrowserView.swift','Views/Settings/MountDetailView.swift','Views/Settings/SharedFoldersSettingsView.swift']:
  assert NEW+'.files' in (I/p).read_text(),p
 for key in ['com.apple.developer.icloud-container-identifiers','com.apple.developer.ubiquity-container-identifiers']:assert pl(I/'Minis.entitlements')[key]==['iCloud.'+NEW]
 assert 'path = MinisMod.app;' in project and 'Minis.app/Minis.debug.dylib' not in project
 scheme=(I/'Minis.xcodeproj/xcshareddata/xcschemes/Minis.xcscheme').read_text()
 assert 'BuildableName = "MinisMod.app"' in scheme and 'BuildableName = "Minis.app"' not in scheme
 print('BUNDLE_ID_SOURCE_PASS targets=4 legacy_entries='+str(sum(actual.values())))
 return allowed
def embedded(b):
 assert struct.unpack_from('<I',b)[0]==0xfeedfacf; n=struct.unpack_from('<I',b,16)[0]; cur=32;sig=None
 for _ in range(n):
  cmd,size=struct.unpack_from('<II',b,cur);assert size>=8
  if cmd==0x1d:
   off,length=struct.unpack_from('<II',b,cur+8);sig=b[off:off+length]
  cur+=size
 assert sig is not None
 magic,length,count=struct.unpack_from('>III',sig);assert magic==0xfade0cc0 and length<=len(sig)
 for i in range(count):
  slot,off=struct.unpack_from('>II',sig,12+i*8)
  if slot==5:
   magic,size=struct.unpack_from('>II',sig,off);assert magic==0xfade7171
   return plistlib.loads(sig[off+8:off+size])
 raise AssertionError('missing embedded entitlements')
def ipa(path,signed,allowed):
 pattern=rb'com\.gonepaul\.minismod[A-Za-z0-9_.-]*'
 allow={m.decode() for x in allowed for m in re.findall(pattern,x['line'].encode())}
 with zipfile.ZipFile(path) as z:
  assert z.testzip() is None
  base='Payload/MinisMod.app/'
  assert not any(n.startswith('Payload/Minis.app/') or n==base+'Minis' for n in z.namelist()), 'stale Minis product'
  assert len([n for n in z.namelist() if n.endswith('.appex/Info.plist')])==3
  for key,(exe,tail,ent) in TARGETS.items():
   info=plistlib.loads(z.read(base+tail+'Info.plist')); assert info['CFBundleIdentifier']==IDS[key],key
   assert info['CFBundleExecutable']==exe
   assert info['CFBundleShortVersionString']=='1.16' and info['CFBundleVersion']=='11601', key
   assert info['MinimumOSVersion']==('16.2' if key=='widget' else '16.0'),key
   b=z.read(base+tail+exe); hits={m.decode() for m in re.findall(pattern,b)};assert hits<=allow,(key,sorted(hits-allow))
   if signed:
    actual=embedded(b);assert actual==pl(I/ent),key+' entitlements'
   print('BUNDLE_ID_IPA_TARGET_PASS',key,IDS[key],'embedded_checked='+str(signed),'legacy_tokens='+str(len(hits)))
  check_info(plistlib.loads(z.read(base+'Info.plist')),plistlib.loads(z.read(base+'PlugIns/MinisFileProvider.appex/Info.plist')))
 print('BUNDLE_ID_IPA_PASS signed='+str(signed))
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--ipa');p.add_argument('--signed',action='store_true');a=p.parse_args();allowed=source()
 if a.ipa:ipa(a.ipa,a.signed,allowed)

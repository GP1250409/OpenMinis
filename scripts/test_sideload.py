#!/usr/bin/env python3
import plistlib
from check_jit_symbols import check
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from sideload_ipa import BASE, INFO, MAIN, ORIGINAL, PLUGINS, convert, tasks, validate_id

ROOT = Path(__file__).resolve().parents[1]
IOS = ROOT / 'src/ios'

def text(rel):
    return (IOS/rel).read_text()

class SideloadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.src = Path(self.temp.name)/'stage.zip'
        self.out = self.src.with_suffix('.ipa')

    def fixture(self, count=3, signed=False, injected=False, flags=True):
        p = plistlib.loads((IOS/'Info.plist').read_bytes())
        p.update(CFBundleIdentifier=ORIGINAL, CFBundleExecutable='MinisMod')
        with ZipFile(self.src, 'w', ZIP_DEFLATED) as z:
            z.writestr(INFO, plistlib.dumps(p))
            item = ZipInfo(MAIN)
            item.external_attr = 0o100755 << 16
            z.writestr(item, b'AppGroupFallback MinisSideloadAutoV1 MinisPreMapGuardV1' if flags is True else flags or b'original')
            z.writestr(BASE+'Frameworks/Example.framework/Example', b'unchanged')
            z.writestr(BASE+'docs/中文.md', b'test')
            if signed: z.writestr(BASE+'embedded.mobileprovision',b'fixture')
            if injected: z.writestr(BASE+'MinisModGroupFix_v20.dylib', b'fixture')
            for n in range(count): z.writestr(PLUGINS+str(n)+'.appex/Info.plist', b'fixture')

    def test_standalone(self):
        self.fixture()
        bundle = 'org.example.MinTest'
        convert(self.src,self.out,bundle)
        with ZipFile(self.out) as z:
            info = plistlib.loads(z.read(INFO))
            self.assertEqual(info['CFBundleIdentifier'],bundle)
            self.assertEqual(info['BGTaskSchedulerPermittedIdentifiers'],tasks(bundle))
            self.assertTrue(info['MinisSideload'])
            self.assertFalse(any('.appex' in s for s in z.namelist()))
            self.assertEqual(z.read(BASE+'docs/中文.md'), b'test')
        with self.assertRaises(ValueError): convert(self.src,self.out,bundle)

    def test_reserved_and_invalid(self):
        for bundle in ('','*','123456789A.example.app','bad/id','org.test.*','x..y','com.apple.mail','app.openminis.bot','test\nname','com.minismod.AgentWidget'):
            with self.subTest(bundle=bundle), self.assertRaises(ValueError): validate_id(bundle)
        validate_id(ORIGINAL)

    def test_wrong_input(self):
        for opts in (dict(count=2),dict(flags=False),dict(signed=True),dict(injected=True)):
            self.fixture(**opts)
            with self.subTest(opts=opts), self.assertRaises(ValueError): convert(self.src,self.out,ORIGINAL)

    def test_policy_markers(self):
        for binary in [b'AppGroupFallback MinisSideloadAOTOnly',
                       b'AppGroupFallback MinisSideloadAutoV1',
                       b'AppGroupFallback MinisPreMapGuardV1',
                       b'MinisSideloadAutoV1 MinisPreMapGuardV1',
                       b'AppGroupFallback MinisSideloadAutoV1 MinisPreMapGuardV1 MinisSideloadAOTOnly']:
            self.fixture(flags=binary)
            with self.subTest(binary=binary), self.assertRaises(ValueError):
                convert(self.src,self.out,ORIGINAL)

    def test_library_flavor(self):
        common = ['0000 T _jit_describe', '0001 T _jit_control', '0002 T _jit_units_begin']
        side = common + ['0003 T _minis_sideload_guard_version', '  U _minis_sideload_jit_authorization']
        check(common, 'original')
        check(side, 'sideload')
        for symbols, flavor in [(common,'sideload'), (side,'original'), (side[:-1],'sideload'),
                                (side[1:],'sideload'), (side,'unknown')]:
            with self.assertRaises(ValueError): check(symbols, flavor)

    def test_storage(self):
        self.assertIn('appendingPathComponent("AppGroupFallback"',text('Shared/Platform/AppDirectories.swift'))
        self.assertEqual(text('Agent/Chat/AIChatViewModel+RequestBudget.swift').count('AppDirectories.minisDataRoot'),2)
        app=text('MinisApp.swift')
        self.assertNotIn('forSecurityApplicationGroupIdentifier: "group.com.minismod")!',app)
        self.assertIn('prepareProviderStorage(AIChatViewModel.minisAppGroupRoot, FileManager.default)',app)
        self.assertIn('SoulStore.ensureExists()',app)

    def test_files(self):
        self.assertIn('asCopy: true',text('Shared/Platform/MinisDocumentImport.swift'))
        for file in ('Views/Chat/AIChatView/AIChatView.swift','Views/Settings/BackupRestoreView.swift'):
            self.assertIn('.minisFileImporter(',text(file))
        for file in ('Agent/Backup/BackupShareSheet.swift','Views/Settings/MountedFoldersSettingsView.swift'):
            self.assertIn('forOpeningContentTypes: [.folder])',text(file))

    def test_modes(self):
        kernel=text('iSH/ISHKernel.m')
        self.assertIn('atomic_store(&minisJITDenial, decision)', kernel)
        self.assertIn('return denial ?: minisEvaluateJIT(choice)', kernel)
        self.assertIn('minis_sideload_guard_version()', kernel)
        self.assertIn('if (on && forced', kernel)
        self.assertIn('dispatch_once(&once, ^{', kernel)
        self.assertIn('scripts/test_jit.py', (ROOT/'.github/workflows/build-ios.yml').read_text())
        self.assertIn('setenv("ISH_JIT_AOT_ONLY", "1", 1)',kernel)
        self.assertIn('objectForKey:AOJITEnabledDefaultsKey] == nil) return YES;',kernel)
        self.assertIn('static var isEnabled: Bool {\n        #if MINIS_SIDELOAD\n        return false',text('Agent/Sync/V2/SyncV2Bootstrap.swift'))
        self.assertIn('func start() async {\n        #if MINIS_SIDELOAD\n        return',text('Agent/Sync/CloudSyncEngine.swift'))
        y=(ROOT/'.github/workflows/build-ios.yml').read_text()
        for s in ('default: original','SWIFT_FLAGS+=" MINIS_SIDELOAD"','MINIS_SIDELOAD=1','scripts/sideload_ipa.py','scripts/bundle_identity_check.py --ipa out/original-stage.zip'):
            self.assertIn(s,y)

if __name__ == '__main__': unittest.main()

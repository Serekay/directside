"""Compile DirectSide locally with an Apple SDK, LLVM and a prepared Swift image.

The unsigned base IPA supplies unchanged compiled assets only. Swift and the
signing core are rebuilt; the authentication library is a separate native input.
No signing account, device connection or GitHub Actions run is required.
"""
import argparse
import ast
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import uuid
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT=Path(__file__).resolve().parents[1]

def run(args,**kwargs):
    subprocess.run([str(x) for x in args],cwd=ROOT,check=True,**kwargs)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk',required=True,type=Path)
    parser.add_argument('--tools',required=True,type=Path,help='LLVM directory with clang.exe, llvm-ar.exe and ld64.lld.exe')
    parser.add_argument('--auth-library',required=True,type=Path,help='TCI-only ARM64 libdirectside_mac_adi.a built with the same Rust version')
    parser.add_argument('--base-ipa',required=True,type=Path,help='Unsigned DirectSide IPA containing the unchanged application resources')
    parser.add_argument('--swift-image',required=True,help='Local Docker image with Swift and the Darwin SDK resource overlay at /opt/directside-swift')
    parser.add_argument('--output',type=Path,default=ROOT/'build/ios-local/output')
    args=parser.parse_args()
    sdk=args.sdk.resolve();tools=args.tools.resolve();auth=args.auth_library.resolve();base=args.base_ipa.resolve();out=args.output.resolve()
    for path in [sdk/'SDKSettings.plist',tools/'clang.exe',tools/'llvm-ar.exe',tools/'ld64.lld.exe',auth,base]:
        if not path.exists():raise RuntimeError('Missing local build input: '+str(path))
    settings=plistlib.loads((sdk/'SDKSettings.plist').read_bytes())
    sdk_version=str(settings['Version'])
    values={}
    for node in ast.parse((ROOT/'ui/updates.py').read_text(encoding='utf-8')).body:
        if isinstance(node,ast.Assign):
            for target in node.targets:
                if isinstance(target,ast.Name) and target.id in ['VERSION','BUILD']:values[target.id]=ast.literal_eval(node.value)
    out.mkdir(parents=True,exist_ok=True)
    env={**os.environ,'RUSTUP_HOME':str(ROOT/'.tools/rustup'),'CARGO_HOME':str(ROOT/'.tools/cargo'),'CARGO_BUILD_JOBS':'2','CC_SHELL_ESCAPED_FLAGS':'1',
         'SDKROOT':str(sdk),'IPHONEOS_DEPLOYMENT_TARGET':'17.0','CC_aarch64_apple_ios':str(tools/'clang.exe'),
         'AR_aarch64_apple_ios':str(tools/'llvm-ar.exe'),'CFLAGS_aarch64_apple_ios':'-isysroot "'+sdk.as_posix()+'" -miphoneos-version-min=17.0'}
    env['PATH']=str(ROOT/'.tools/cargo/bin')+os.pathsep+env['PATH']
    run([ROOT/'.tools/cargo/bin/cargo.exe','+stable-x86_64-pc-windows-gnu','build','--locked','--release','--lib','--target','aarch64-apple-ios'],env=env)
    # The mounted output is project-relative; arbitrary output folders are rejected.
    relative=out.relative_to(ROOT).as_posix()
    name='directside-ios-build-'+uuid.uuid4().hex[:12]
    try:
        run(['docker','run','--rm','-d','--name',name,'--cpus=2','--memory=6g','-v',str(ROOT)+':/work','-v',str(sdk)+':/sdk:ro',args.swift_image,'sleep','infinity'])
        command='cd /work; swiftc -emit-object -whole-module-optimization -O -swift-version 5 -parse-as-library -module-name DirectSide -target arm64-apple-ios17.0 -sdk /sdk -resource-dir /opt/directside-swift -I /usr/lib/swift/shims -import-objc-header ios/DirectSide/Bridge.h ios/DirectSide/*.swift -o '+relative+'/DirectSide.o'
        # Pass the output via an environment variable rather than interpolating shell syntax.
        command=command.rsplit(' -o ',1)[0]+' -o "$DIRECTSIDE_OBJECT"'
        run(['docker','exec','-e','DIRECTSIDE_OBJECT=/work/'+relative+'/DirectSide.o',name,'bash','-c',command])
    finally:
        subprocess.run(['docker','stop',name],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    executable=out/'DirectSide'
    command=[tools/'ld64.lld.exe','-arch','arm64','-platform_version','ios','17.0',sdk_version,'-syslibroot',sdk,'-e','_main','-dead_strip','-ObjC','-no_adhoc_codesign','-o',executable,out/'DirectSide.o',ROOT/'target/aarch64-apple-ios/release/libdirectside_core.a',auth,'-L',sdk/'usr/lib/swift','-rpath','/usr/lib/swift','-rpath','@executable_path/Frameworks']
    for framework in ['UIKit','SwiftUI','Foundation','Security','SystemConfiguration','CoreFoundation','AVFoundation','VisionKit','Network','UserNotifications']:command+=['-framework',framework]
    run(command+['-liconv','-lresolv','-lSystem','-lobjc','-lc++','-lz'])
    header=struct.unpack('<8I',executable.read_bytes()[:32])
    if header[0]!=0xfeedfacf or header[1]!=0x100000c or header[2]!=0:raise RuntimeError('Expected an ARM64 iOS executable, not an ARM64e-only or host binary')
    from importlib.util import spec_from_file_location,module_from_spec
    spec=spec_from_file_location('ipa_check',ROOT/'scripts/verify-directside-ipa.py');check=module_from_spec(spec);spec.loader.exec_module(check)
    check.verify(base)
    ipa=out/'DirectSide.ipa'
    with ZipFile(base) as old,ZipFile(ipa,'w',ZIP_DEFLATED) as packed:
        info=plistlib.loads(old.read('Payload/DirectSide.app/Info.plist'))
        prefix='Payload/DirectSide.app/'
        binary=prefix+info['CFBundleExecutable']
        info['CFBundleShortVersionString']=values['VERSION'];info['CFBundleVersion']=str(values['BUILD'])
        info['DTSDKName']='iphoneos'+sdk_version;info['DTPlatformVersion']=sdk_version
        for key in ['DTXcode','DTXcodeBuild','BuildMachineOSBuild']:info.pop(key,None)
        for entry in old.infolist():
            if entry.filename==binary or '/_CodeSignature/' in entry.filename or entry.filename.endswith('/embedded.mobileprovision'):continue
            data=plistlib.dumps(info) if entry.filename==prefix+'Info.plist' else old.read(entry)
            packed.writestr(entry,data)
        entry=ZipInfo(binary);entry.create_system=3;entry.external_attr=0o100755<<16;entry.compress_type=ZIP_DEFLATED
        packed.writestr(entry,executable.read_bytes())
    check.verify(ipa)
    print('Built locally:',ipa)

if __name__=='__main__':main()

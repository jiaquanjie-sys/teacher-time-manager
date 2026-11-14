from pathlib import Path
import tarfile,shutil
root=Path('D:/teacher-time-manager')
server=root/'server'
s=(server/'deploy/phone-accounts-release.sh').read_text(encoding='utf-8')
s=s.replace('phone-accounts','wallpapers').replace('db515b3486bbdc849c59294125e62a77b064b12399779e0504784e1efd9055fa','1e1212eb75be6a03417cd2860d6662d1dd06a3f5c82acd5bce3de9072c511c96').replace('fb126362850ba6d79a8fbe53eeed64270bea13997a06393a595bf762be758845','c0cdd021a7507533fdea01cdcf54f4cf74b28e6dc0824cb43e08227ec666407d').replace('"account_profiles"','"account_profiles","managed_wallpapers"')
(server/'deploy/wallpapers-release.sh').write_text(s,encoding='utf-8',newline='\n')
with tarfile.open(server/'deploy/teacher-time-wallpapers-release.tar','w') as archive:
 for name in ['src','test','package.json']: archive.add(server/name,arcname=name)
target=root/'packaging/cloud-0.2.17'
target.mkdir(parents=True,exist_ok=True)
for name in ['lib','assets','third_party','windows','installer']:
 shutil.copytree(root/'app_flutter'/name,target/name,dirs_exist_ok=True,ignore=shutil.ignore_patterns('ephemeral','plugin_symlinks','output'))
for name in ['pubspec.yaml','pubspec.lock']:
 shutil.copy2(root/'app_flutter'/name,target/name)
print('Server deployment archive and isolated installer source ready')

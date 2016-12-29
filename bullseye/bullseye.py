import zipfile
import os

ANDROID_VERSION = "android-6.0.1"
AOSP_ROOT = "/home/dirk/FPIIM/"

def is_patch_applied_in(root, patch):
    found = os.system('( cd {root}{project} && git log --oneline --grep={changeid} | grep [a-Z] >/dev/null )'.format(root=root, project=patch.project, changeid=patch.changeID)) == 0
    print ("{filename}: {result}".format(filename=patch.filename,
     result="applied." if found  else "missing."))


class BulletinPatch:
    def __init__(self, zipFile, filename):
        self.project = "/".join(filename.split('/')[2:-1])
        self.filename = filename
        self.zipFile = zipFile
        self.changeID = self.find_last_changeID()
    
    def __repr__(self):
        return self.changeID
    
    def find_last_changeID(self):
        """ 
        Find the last mentioned changeID in commit
        """
        changeID=None
        patchfile = self.zipFile.open(self.filename)
        for l in patchfile.readlines():
            if l.startswith("Change-Id"):
                changeID = l.split()[1]
            if l.startswith("---"):
                break
        patchfile.close
        return changeID


class BulletinZipFile:
    def __init__(self, filename):
        self.filename = filename
        self.zipFile  = zipfile.ZipFile(filename)

    def getBulletinPatches(self):
        patchlist = [x for x in self.zipFile.namelist()
          if "android-6.0.1" in x and ".patch" in x]
        patches = map(lambda x:BulletinPatch(self.zipFile,x),  patchlist )
        return {x.project: x for x in patches }
    
import glob
for fn in glob.glob("*.zip"):
    print("\n\n *** {} ***\n".format(fn))
    bf = BulletinZipFile(fn)
    map(lambda x: is_patch_applied_in(AOSP_ROOT,x),bf.getBulletinPatches().values())

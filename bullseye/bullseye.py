import zipfile
import os

ANDROID_VERSION = "android-6.0.1"
AOSP_ROOT = "/home/dirk/FPIIM/"
TMPBRANCHNAME = "secpatch_tmp"
class BulletinPatch:
    def __init__(self, zipFile, filename):
        self.project = "/".join(filename.split('/')[2:-1])
        self.filename = filename
        self.zipFile = zipFile
        self.changeID = self.find_last_changeID()
    
    def __repr__(self):
        return self.filename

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

    def handle(self, root):
        if not self.is_applied_in(root):
            self.apply_in(root)
        else:
            print("[BE]: {} already applied.".format(self.filename))

    def is_applied_in(self, root):
        found = os.system('( cd {root}{project} && git log --oneline --grep={changeid} | grep [a-Z] >/dev/null )'.format(root=root, project=self.project, changeid=self.changeID)) == 0
        return found
    
    def apply_in(self, root):
        self.zipFile.extract(self.filename, "/tmp/")
        applies = os.system('( cd {root}{project} && repo start {tmpbranchname} . ; git am -3 {filename}  )'.format(root=root, project=self.project, tmpbranchname=TMPBRANCHNAME, filename="/tmp/"+self.filename)) == 0
        if not applies:
            print("[BE]: {} doesnt apply.".format(self.filename))
            os.system('( cd {root}{project} && git am --abort && git reset --hard )'.format(root=root, project=self.project))
            os.system('( cd {root}{project} && git reset --hard )'.format(root=root, project=self.project))
            os.system('( cd {root}{project} && repo sync .)'.format(root=root, project=self.project))
        else:
            print("[BE]: {} applies... resetting.".format(self.filename))
            #os.system('( cd {root}{project} && git reset HEAD~1 --hard )'.format(root=root, project=self.project))


class BulletinZipFile:
    def __init__(self, filename):
        self.filename = filename
        self.zipFile  = zipfile.ZipFile(filename)

    def getBulletinPatches(self):
        patchlist = [x for x in self.zipFile.namelist()
          if "android-6.0.1" in x and ".patch" in x]
        patches = map(lambda x:BulletinPatch(self.zipFile,x),  patchlist )
        return patches
    
import glob
for fn in sorted(glob.glob("*.zip")):
    print("\n\n [BE]: {} [BE]:\n".format(fn))
    bf = BulletinZipFile(fn)
    patches = bf.getBulletinPatches()
    for i in sorted(patches, key=lambda x: x.filename):
        i.handle(AOSP_ROOT)

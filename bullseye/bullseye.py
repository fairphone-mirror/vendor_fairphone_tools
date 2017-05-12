import zipfile
import os

ANDROID_VERSION = "android-6.0.1"
AOSP_ROOT = "/home/dirk/FPIIM/"
TMPBRANCHNAME = "GSB-2017-05"

class BulletinPatch:
    def __init__(self, zipFile, filename):
        self.project = "/".join(filename.split('/')[3:-1])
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
        patchfile.close()
        return changeID

    def find_issues_for_patch(self):
        res = []
        issuelist = [x for x in self.zipFile.namelist()
            if "issue-mapping/ANDROID-" in x]
        for issue in issuelist:
            issuefile = self.zipFile.open(issue)
            for l in issuefile.readlines():
                tmp_name = "."+ self.filename[7:]
                if tmp_name in l:
                    res.append("A-"+issue.split("patches/issue-mapping/ANDROID-")[1])
            issuefile.close()
        return res

    def handle(self, root):
        if not self.is_applied_in(root):
            print("[BE]: {} seems to be not applied.".format(self.filename))
            if True:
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
            print("[BE]: {} applies...".format(self.filename))
            print("[BE]: Issues {} ".format(self.find_issues_for_patch()))
            try:
                input("Press enter to continue")
            except:
                pass
            os.system('( cd {root}{project} && git commit --amend )'.format(root=root, project=self.project, tmpbranchname=TMPBRANCHNAME))
        #   os.system('( cd {root}{project})'.format(root=root, project=self.project, tmpbranchname=TMPBRANCHNAME))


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
for fn in sorted(glob.glob("bulletin_2017_05_preview.zip")):
    print("\n\n [BE]: {} [BE]:\n".format(fn))
    bf = BulletinZipFile(fn)
    patches = bf.getBulletinPatches()
    for i in sorted(patches, key=lambda x: x.filename):
        i.handle(AOSP_ROOT)

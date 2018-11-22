#!/usr/bin/env python3
import zipfile
import os
import argparse
import re

from manifest import AndroidManifest, ProjectNotFoundError


# Handle special kernel snippet names before the machine-readable metadata
# introduced in August 2017. Before that:
#   - ASB of 2017-05 introduces e.g.:
#     - ANDROID-32402303
#     - ANDROID-36000515_1
#   - ASB of 2017-06 introduces e.g.:
#     - ANDROID-35472278_dsx
#   - ASB of 2017-07 introduces e.g.:
#     - ANDROID-34620535_kernel3.10
KERNEL_SNIPPETS_FILENAME_PATTERN = re.compile(
    r"code_snippets/ANDROID-(?P<android_id>[0-9]+)"
    r"(_(?P<subpatch>[0-9]+)|_(kernel)?(?P<kernel>[0-9]\.[0-9]+)|"
    r"(?P<extra>.*))?$"
)


args = None


def exec_command(command):
    if args.quiet:
        command = "( {command} ) 1>/dev/null 2>/dev/null".format(
            command=command
        )
    return os.system(command)


class BulletinPatch(object):
    def __init__(self, zip_file, filename, manifest):
        self.aosp_project = self._get_aosp_project(filename)

        if self.aosp_project in manifest.projects:
            self.project_rel_path = manifest.projects[self.aosp_project]
            self.project_abs_path = os.path.join(
                args.aosp_root, self.project_rel_path
            )
        else:
            raise ProjectNotFoundError(self.aosp_project)

        self.filename = filename
        self.zip_file = zip_file
        self.change_id = self.find_last_change_id()

    def __repr__(self):
        return self.filename

    def _get_aosp_project(self, filename):
        dirs_to_skip = 2 if args.use_old_format else args.ignore_n_leading
        return "/".join(filename.split("/")[dirs_to_skip:-1])

    def find_last_change_id(self):
        """Find the Change-Id mentioned last in the patch.

        Returns:
            The Change-Id identifying the patch, or `None` if none was found.

        """
        change_id = None
        with self.zip_file.open(self.filename) as patchfile:
            for raw_line in patchfile:
                # TODO: Currently we actually expect a patch file here, but also
                # get passed in zipped kernel patch files, which of course can't
                # be parsed directly. This causes the decoding from bytes to
                # string to fail, which we ignore for now.
                line = raw_line.decode("utf-8", errors='ignore')
                if line.startswith("Change-Id"):
                    change_id = line.split()[1]
                if line.startswith("---"):
                    break
        return change_id

    def find_issues_for_patch(self):
        res = []
        issuelist = [
            x for x in self.zip_file.namelist() if "issue-mapping/ANDROID-" in x
        ]
        for issue in issuelist:
            issuefile = self.zip_file.open(issue)
            for l in issuefile.readlines():
                tmp_name = self.filename[8:]
                if tmp_name in l:
                    res.append(
                        "A-" + issue.split("patches/issue-mapping/ANDROID-")[1]
                    )
            issuefile.close()
        return res

    def get_description(self):
        if args.display_all:
            return "{} {} {}".format(
                str(self.find_issues_for_patch()),
                self.aosp_project,
                os.path.basename(self.filename),
            )
        elif args.use_a_number:
            return self.find_issues_for_patch()
        else:
            return self.aosp_project + " " + os.path.basename(self.filename)

    def handle(self):
        if not self.change_id:
            print(
                "[BE]: Unable to verify patch, could not determine its "
                "Change-Id: {}.".format(self.get_description())
            )
            return

        if not self.is_applied():
            print("[BE]: Not yet applied: {}".format(self.get_description()))
            if args.apply_to_branch is not None:
                self.apply()
        else:
            print("[BE]: Already applied: {}".format(self.get_description()))

    def is_applied(self):
        assert self.change_id
        found = (
            exec_command(
                "( cd {path} && git log --oneline --grep={changeid} | "
                " grep [a-Z] >/dev/null )".format(
                    path=self.project_abs_path, changeid=self.change_id
                )
            )
            == 0
        )
        return found

    def rollback(self):
        print("[BE]:    Roling back... ".format(self.filename))
        exec_command(
            "( cd {path} && git am --abort && git reset --hard )".format(
                path=self.project_abs_path
            )
        )
        exec_command(
            "( cd {path} && git reset --hard )".format(
                path=self.project_abs_path
            )
        )
        exec_command(
            "( cd {path} && repo sync .)".format(path=self.project_abs_path)
        )

    def amend(self):
        print(
            "[BE]: This patch addresses {} ".format(
                self.find_issues_for_patch()
            )
        )
        try:
            input("Press enter to continue and change the commit message.")
        except (KeyboardInterrupt, EOFError):
            pass

        os.system(
            "( cd {path} && git commit --amend )".format(
                path=self.project_abs_path, tmpbranchname=args.apply_to_branch
            )
        )

    def apply(self):
        self.zip_file.extract(self.filename, "/tmp/")
        print("[BE]:    Applying {}.".format(self.filename.split("/")[-1]))
        print("[BE]:      for Project {}.".format(self.project))
        applies = (
            exec_command(
                "( cd {path} && repo start {tmpbranchname} . ;"
                " git am -3 {filename}  )".format(
                    path=self.project_abs_path,
                    tmpbranchname=args.apply_to_branch,
                    filename="/tmp/" + self.filename,
                )
            )
            == 0
        )
        if not applies:
            print("[BE]:    FAIL: doesn't apply.".format(self.filename))
            self.rollback()
        else:
            print("[BE]:    SUCCESS: applied.".format(self.filename))
            if not args.skip_amend and not args.dry_run:
                self.amend()


class KernelPatch(BulletinPatch):
    def __init__(
        self,
        zip_file,
        filename,
        project_paths,
        android_id,
        subpatch,
        kernel,
        extra,
    ):
        super(KernelPatch, self).__init__(zip_file, filename, project_paths)

        self.android_id = "A-" + android_id
        self.subpatch = subpatch
        self.kernel = kernel
        self.extra = extra

    def _get_aosp_project(self, filename):
        return "kernel/msm"

    def get_description(self):
        return "(snippet) " + str(super(KernelPatch, self).get_description())

    def find_issues_for_patch(self):
        return [self.android_id]


class BulletinZipFile:
    def __init__(self, filename, manifest):
        self.filename = filename
        self.zip_file = zipfile.ZipFile(filename)
        self.manifest = manifest

    def get_bulletin_patches(self):
        patches = []
        for item in self.zip_file.namelist():
            try:
                if not args.skip_snippets:
                    match = KERNEL_SNIPPETS_FILENAME_PATTERN.search(item)
                    if match:
                        patches.append(
                            KernelPatch(
                                self.zip_file,
                                item,
                                self.manifest,
                                match.group("android_id"),
                                match.group("subpatch"),
                                match.group("kernel"),
                                match.group("extra"),
                            )
                        )
                if (
                    not args.skip_patches
                    and "android-{}".format(args.version) in item
                    and ".patch" in item
                ):
                    patches.append(
                        BulletinPatch(self.zip_file, item, self.manifest)
                    )
            except ProjectNotFoundError as e:
                print(
                    (
                        "Project {project} not found in the manifest, ignoring "
                        "patch {patch}"
                    ).format(patch=item, project=e.project)
                )

        return patches


def make_arg_parser():
    parser = argparse.ArgumentParser(
        description="Apply or check for security bulletins."
    )
    parser.add_argument(
        "--aosp-root",
        required=True,
        type=str,
        help="Path to AOSP root directory",
    )
    parser.add_argument(
        "--zipfile",
        required=True,
        type=str,
        help="Path to Security Bulletin zipfile",
    )
    parser.add_argument(
        "--apply-to-branch",
        type=str,
        help="Branch to apply patches to, if this option is set patches will "
        "be applied to this branch. WARNING: This branch will abandoned if it "
        "exists already.",
    )
    parser.add_argument(
        "--use-a-number",
        action="store_true",
        help="Display A-number instead of patch path",
    )
    parser.add_argument(
        "--display-all",
        action="store_true",
        help="Display both the A-number and the patch path",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Do rollback after applying the patch",
    )
    parser.add_argument(
        "--skip-amend", action="store_true", help="Skip amend step"
    )
    parser.add_argument(
        "--skip-abandon",
        action="store_true",
        help="Skip abandoning the target repo branch",
    )
    parser.add_argument(
        "--skip-patches", action="store_true", help="Skip the bulletin patches"
    )
    parser.add_argument(
        "--skip-snippets",
        action="store_true",
        help="Skip the bulletin code snippets (kernel)",
    )
    parser.add_argument(
        "--quiet",
        action="store_true",
        help="Be a bit quieter. (Surpress git output)",
    )
    parser.add_argument(
        "--use-old-format",
        action="store_true",
        help="Use old ZIPfile format. Equivalent to `--ignore-n-leading 2`.",
    )
    parser.add_argument(
        "--ignore-n-leading",
        type=int,
        default=3,
        help="Number of leading slashes to ignore from path of patches in ZIP "
        "file. Default: 3.",
    )
    parser.add_argument(
        "--version", default="7.1.2", help="Android version (e.g. 7.1.2)."
    )
    return parser


def handle_zipfile(path_to_zip, manifest):
    bf = BulletinZipFile(path_to_zip, manifest)
    patches = bf.get_bulletin_patches()
    for i in sorted(patches, key=lambda x: x.filename):
        i.handle()


def rollback():
    print("Abandoning repo branch {}".format(args.apply_to_branch))
    exec_command(
        "( cd {root} && repo  abandon {branch_name})".format(
            root=args.aosp_root, branch_name=args.apply_to_branch
        )
    )


if __name__ == "__main__":
    parser = make_arg_parser()
    args = parser.parse_args()
    manifest = AndroidManifest(
        os.path.join(args.aosp_root, ".repo", "manifest.xml")
    )
    if args.apply_to_branch is not None and not args.skip_abandon:
        rollback()
    handle_zipfile(args.zipfile, manifest)
    if args.dry_run:
        print("Was dry run ...rolling back.")
        rollback()

#!/usr/bin/env python3

# Copyright 2024-2025 Fairphone B.V.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

"""Create missing Gerrit projects from an Android manifest xml.

Parse projects in an Android repo manifest file, query existing projects on a Gerrit instance and
create missing projects as required.

Naturally, this tool requires admin access on the target Gerrit instance.
"""


import argparse
from pathlib import Path
import subprocess
import sys
from typing import Set

from lxml import etree

DEFAULT_GERRIT_ADDRESS = "review.fairphone.software"
DEFAULT_GERRIT_PARENT_PROJECT = "Acl/Android"


def info(message: str) -> None:
    """Print a information log message."""
    print(f"INFO: {message}")


def fail(message: str) -> None:
    """Print a failure log message and exit with error code 1."""
    print(f"ERROR: {message}")
    sys.exit(1)


def build_cmdline_arguments() -> argparse.ArgumentParser:
    """Parse the command line arguments.

    Returns:
        argparse Namespace containing the parsed command line arguments of this
        script.

    """
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.ArgumentDefaultsHelpFormatter,
    )

    parser.add_argument(
        "--create-projects",
        action="store_true",
        default=False,
        help=(
            "Set this to actually create projects. Without this, no changes will be made on the "
            "Gerrit instance."
        ),
    )
    parser.add_argument(
        "-u",
        "--gerrit-address",
        type=str,
        default=DEFAULT_GERRIT_ADDRESS,
        help="Gerrit host SSH address including username and port if required.",
    )
    parser.add_argument(
        "-p",
        "--parent-project",
        type=str,
        default=DEFAULT_GERRIT_PARENT_PROJECT,
        help="Gerrit parent project for the newly created projects.",
    )
    parser.add_argument(
        "manifest_file",
        type=str,
        nargs="+",
        help="One or more repo manifest xmls from which to read required projects.",
    )

    return parser


def parse_manifest_projects(manifest_file: Path) -> Set[str]:
    """List projects in Android repo manifest xml file."""
    parser = etree.XMLParser(remove_comments=True, remove_blank_text=True)
    tree = etree.parse(manifest_file, parser=parser)

    info(f"Parsing manifest {manifest_file}...")

    projects: Set[str] = set()
    for project in tree.findall("project"):
        project_name = project.get("name")
        if not project_name:
            info(f"Project doesn't have name set, falling back to path: {project}")
            project_name = project.get("path")
        if not project_name:
            fail(f"Project has neither name nor path attribute: {project}")
        projects.add(str(project_name))

    return projects


def check_missing_projects(args: argparse.Namespace, required_projects: Set[str]) -> Set[str]:
    """List projects not present on Gerrit instance."""
    info("Querying existing Gerrit projects...")
    cmd_ls_projects = ["ssh", args.gerrit_address, "gerrit", "ls-projects"]
    result = subprocess.run(cmd_ls_projects, capture_output=True, check=True)
    gerrit_projects = result.stdout.decode("utf-8").split("\n")
    missing_projects = required_projects - set(gerrit_projects)
    info(
        f"Found {len(gerrit_projects)} existing projects, {len(missing_projects)} missing projects."
    )
    return missing_projects


def create_gerrit_projects(args: argparse.Namespace, new_projects: Set[str]) -> None:
    """Create a list of projects on a Gerrit instance."""
    # create projects in predictable order
    new_projects_sorted = sorted(new_projects)
    if not args.create_projects:
        info("NOT creating new projects because --create-projects is not set. Missing projects:")
        for project in new_projects_sorted:
            print(project)
        return

    info("Creating missing projects...")
    cmd_create_projects = ["ssh", args.gerrit_address, "gerrit", "create-project"]
    # Gerrit docs suggest args should come after project name
    cmd_create_projects_options = ["--parent", args.parent_project]
    for project in new_projects_sorted:
        cmd = cmd_create_projects + [project] + cmd_create_projects_options
        info(f"Creating project {project}")
        subprocess.run(cmd, capture_output=False, check=True)
    info("Done.")


def main() -> None:
    """Entry point into the create_new_manifest_gerrit_projects command line tool."""
    parser = build_cmdline_arguments()
    args = parser.parse_args()
    required_projects = set().union(
        *(parse_manifest_projects(manifest_file) for manifest_file in args.manifest_file)
    )
    missing_projects = check_missing_projects(args, required_projects)
    create_gerrit_projects(args, missing_projects)


if __name__ == "__main__":
    main()

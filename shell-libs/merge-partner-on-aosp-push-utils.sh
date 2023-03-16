#!/bin/bash

# Copyright 2023 Fairphone B.V.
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

# repo-forall shell script merge-partner-on-aosp-push-helper.sh
#
# This script file is meant to be called by merge-partner-on-aosp-push-helper.sh within a `repo
# forall` environment. It require various variables to be set up and cannot reasonably work as
# stand-alone script.

set -e
set -u

SHELL_LIBS="$(dirname "$(readlink -f "$0")")"
source "${SHELL_LIBS}/merge-partner-on-aosp-push-common.sh"

HEAD_REV=$(git rev-parse HEAD)
TARGET_BRANCH_REFERENCE="${REPO_REMOTE}/$(echo "${REPO_RREV}" | sed "s/refs\/heads\///")"
TARGET_BRANCH_REVISION=$(git rev-parse "${TARGET_BRANCH_REFERENCE}")
RESULT="${REPO_PATH}"

_log() {
    echo >&2 "$@"
}

_print_stats() {
    while IFS= read -r failure_line; do
       _log "  ${failure_line}"
    done < <(printf '%s\n' "$1")
}

_label() {
    local label="$1"
    RESULT="${RESULT};${label}"
}

_fail() {
    local msg=""
    if [ -n "${1:-}" ]; then
        msg=": $1"
    fi
    _log "FAILING on path ${REPO_PATH}${msg}"
    echo "${RESULT};${LABEL_FAILURE}"
    exit 1
}

_finish() {
    local label="${1:-}"
    if [ "${label}" ]; then
        _label "${label}"
    fi
    echo "${RESULT}"
    exit 0
}

# Parse outputs from merge-partner-on-aosp. To actually understand what the nature of a merge
# commit, we need to know what happened during the merge process. There are two distinctive states
# to check for:
# 1) Is the merge empty?
# 2) Were there conflicts during the merge?
# These two things are independent from each other. For example, a merge can have had conflicts, but
# those conflicts might be resolved to an empty merge (i.e., intentionally dropping upstream
# changes). The first question can be answered on the merge commit, the second can only be answered
# while executing the merge.

MERGE_STATS="$(grep -Ee "^${REPO_PATH}:" "${MERGE_STATS_FILE}" | cut -d: -f2-)"
if [ -z "${MERGE_STATS}" ]; then
    _fail "No stats found for project."
fi

# Early out on all sorts of failures, except merge conflicts (tagged differently).
MERGE_FAILURES="$(echo "${MERGE_STATS}" | grep -Fe failure)" || true
if [ -n "${MERGE_FAILURES}" ]; then
    _log "ERROR: merge-partner-on-aosp recorded failures. Aborting. Failures:"
    _print_stats "${MERGE_FAILURES}"
    _fail
fi

if [ -n "$(git status --porcelain)" ]; then
    # Let's just assume this is an unresolved merge conflict.
    _label "${LABEL_MERGE_HAS_CONFLICTS}"
    _label "${LABEL_MERGE_ONGOING}"
    _fail "ERROR: Working directory is not clean. Merge ongoing?"
fi

# Fast-forwarding is not really a use case at the moment. Fail if it was used.
FF_STATS="$(echo "${MERGE_STATS}" | grep -Ee "^ff_")" || true
if [ -n "${FF_STATS}" ]; then
    _log "ERROR: merge-partner-on-aosp performed fast-forward. This is not handled here yet. Stats:"
    _print_stats "${FF_STATS}"
    _fail
fi

# Check for no-op / no new commits
NO_NEW_COMMITS=false
MERGE_NOOP=false
if [ "${HEAD_REV}" = "${TARGET_BRANCH_REVISION}" ]; then
    NO_NEW_COMMITS=true
fi
if echo "${MERGE_STATS}" | grep -qEe '^(merge|stat)_noop'; then
    MERGE_NOOP=true
fi
if [ "${NO_NEW_COMMITS}" != "${MERGE_NOOP}" ]; then
    _fail "Stats file and git repository seem to be in conflicting state:" \
"   No new commits in git: ${NO_NEW_COMMITS}" \
"   Merge reported \"already up-to-date\": ${MERGE_NOOP}"
fi
if [ "${NO_NEW_COMMITS}" = true ]; then
    _finish "${LABEL_NO_NEW_COMMITS}"
fi

_label "${LABEL_NEW_COMMITS}"


# Process various states with local changes

# Sanity check: More than one local commit?
if [ "$(git rev-parse HEAD^1)" = "${TARGET_BRANCH_REVISION}" ]; then
    _label "${LABEL_PARENT_1_IS_TARGET_BRANCH}"
fi

if echo "${MERGE_STATS}" | grep -qwFe push_success; then
    # Could confirm via ls-remote, which is a bit slow though:
    # git ls-remote --refs "${REPO_REMOTE}" "refs/changes/*" | grep -qwF "${HEAD_REV}"
    _label "${LABEL_ALREADY_ON_GERRIT}"
fi

# Question 2 from above: Were there conflicts during the merge?
if echo "${MERGE_STATS}" | grep -qwFe merge_conflict; then
    _label "${LABEL_MERGE_HAS_CONFLICTS}"
else
    _label "${LABEL_MERGE_HAS_NO_CONFLICTS}"
fi

# Question 1 from above: Is the merge empty?
# There are three different, potentially interesting cases:
#   1) Local=upstream -> Current and upstream are identical, maybe differ in history only.
#   2) Resolved to local -> Discarded upstream changes?
#   3) Resolved to upstream -> Discarded local changes?
#   *) All other cases: We do actually merge local and remote changes.

# TODO: Consider checking for consistency with further merge stats: merge_success vs
# merge_success_auto-empty. But merge-partner-on-aosp also check this just in the same way as done
# here, so it _shouldn't_ make any difference.

if git diff --quiet "HEAD^1..HEAD^2"; then # case 1
    _label "${LABEL_MERGE_LOCAL_EQUALS_UPSTREAM}"
elif git diff --quiet "${TARGET_BRANCH_REVISION}..HEAD"; then # case 2
    _label "${LABEL_MERGE_RESOLVED_TO_LOCAL}"
elif git diff --quiet HEAD^2..HEAD; then # case 3
    _label "${LABEL_MERGE_RESOLVED_TO_UPSTREAM}"
else # case 4
    # Here we are in local commits that actually change code.
    _label "${LABEL_MERGE_MIX_LOCAL_UPSTREAM}"
fi

_finish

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

set -e
set -u

usage() {
    echo "Usage: $(basename "$0") <MERGE_STATS_FILE> <REVIEW_TOPIC>"
    echo ""
    echo "  MERGE_STATS_FILE: Run merge-partner-on-aosp with STATS_FILE"
    echo "    environment variable set and input the result here."
    echo "  REVIEW_TOPIC: Basename of Gerrit review topic to push to."
}

MERGE_STATS_FILE="${1:-}"
export REVIEW_TOPIC="${2:-}"
if [ -z "${MERGE_STATS_FILE}" ] || [ -z "${REVIEW_TOPIC}" ]; then
    echo "ERROR: Missing parameter."
    echo ""
    usage
    exit 1
fi

MERGE_STATS_FILE="$(realpath "${MERGE_STATS_FILE}")"
if ! [ -f "${MERGE_STATS_FILE}" ]; then
    echo "ERROR: MERGE_STATS_FILE does not exist: ${MERGE_STATS_FILE}"
    exit 1
fi
export MERGE_STATS_FILE


SHELL_LIBS="$(dirname "$(readlink -f "$0")")/../shell-libs"
source "${SHELL_LIBS}/merge-partner-on-aosp-push-common.sh"


print_stats() {
    local error_log_file="$1"
    repo forall -j30 -g aosp -vc \
        "${SHELL_LIBS}/merge-partner-on-aosp-push-utils.sh 2>>${error_log_file}"
}

echo "== SCANNING PROJECTS =="

# Scan and record error log
ERROR_LOG_FILE="$(mktemp /tmp/merge-partner-on-aosp.XXXXXX)"
PROJECT_STATS="$(print_stats "${ERROR_LOG_FILE}")" || true
# Debug: Failure projects might require further attention, or are just merge conflicts.
while IFS= read -r per_project_stats; do
    project_name="$(echo "${per_project_stats} "| cut -d\; -f1)"
    if echo "${per_project_stats}" | grep -qwF "${LABEL_FAILURE}"; then
        echo "WARNING: Project ${project_name} reported failure"
    fi
    if ! echo "${per_project_stats}" | grep -qwE "(${LABEL_NO_NEW_COMMITS}|${LABEL_PARENT_1_IS_TARGET_BRANCH})"; then
        echo "WARNING: Project ${project_name} has more than 1 local commit. Intended?"
    fi
done < <(printf '%s\n' "${PROJECT_STATS}")
echo ""

# Print detail messages
if [ -s "${ERROR_LOG_FILE}" ]; then
    echo "### Failure logs from project scanning:"
    echo '```'
    cat "${ERROR_LOG_FILE}"
    echo '```'
fi
rm "${ERROR_LOG_FILE}"

push_bypass_review() {
    local projects_list_var="$1"
    export EXPORTED_TOPIC="$2"
    echo "PUSHING directly BYPASSING REVIEW: ${projects_list_var}"
    local projects="${!projects_list_var}"
    if [ -z "${projects}" ]; then
        echo "INFO: No projects in this category."
        return 0
    fi
    # shellcheck disable=SC2086,SC2016
    repo forall ${projects} -vpc '
        set -eux
        TARGET_BRANCH="$(echo ${REPO_RREV} | sed "s/refs\/heads\///")"
        git push "${REPO_REMOTE}" "HEAD:refs/for/${TARGET_BRANCH}" -o topic="${EXPORTED_TOPIC}"
        git push "${REPO_REMOTE}" "HEAD:refs/heads/${TARGET_BRANCH}"
    '
    unset EXPORTED_TOPIC
}

push_for_review() {
    local projects_list_var="$1"
    export EXPORTED_TOPIC="$2"
    echo "PUSHING directly BYPASSING REVIEW: ${projects_list_var}"
    local projects="${!projects_list_var}"
    if [ -z "${projects}" ]; then
        echo "INFO: No projects in this category."
        return 0
    fi
    # shellcheck disable=SC2086,SC2016
    repo forall ${projects} -vpc '
        set -eux
        TARGET_BRANCH="$(echo ${REPO_RREV} | sed "s/refs\/heads\///")"
        git push "${REPO_REMOTE}" "HEAD:refs/for/${TARGET_BRANCH}" -o topic="${EXPORTED_TOPIC}"
    '
    unset EXPORTED_TOPIC
}

_count() {
    if [ -z "${!1}" ]; then
        echo "0"
        return
    fi
    echo "${!1}" | wc -l
}


# Overview stats
count_non_conflict_failures=$(echo -e "${PROJECT_STATS}" | grep -wF "${LABEL_FAILURE}" | grep -cvwFe "${LABEL_MERGE_HAS_CONFLICTS}" || true)
count_no_new_commits=$(echo -e "${PROJECT_STATS}" | grep -cwF "${LABEL_NO_NEW_COMMITS}" || true)
count_already_on_gerrit=$(echo -e "${PROJECT_STATS}" | grep -cwF "${LABEL_ALREADY_ON_GERRIT}" || true)
count_local_commits=$(echo -e "${PROJECT_STATS}" | grep -cwFe "${LABEL_NEW_COMMITS}" || true)
count_merge_conflicts=$(echo -e "${PROJECT_STATS}" | grep -cwFe "${LABEL_MERGE_HAS_CONFLICTS}" || true)
count_merge_no_conflicts=$(echo -e "${PROJECT_STATS}" | grep -cwFe "${LABEL_MERGE_HAS_NO_CONFLICTS}" || true)
count_local_commits_resolved_to_local=$(echo -e "${PROJECT_STATS}" | grep -cwF "${LABEL_MERGE_RESOLVED_TO_LOCAL}" || true)
count_local_commits_resolved_to_upstream=$(echo -e "${PROJECT_STATS}" | grep -cwF "${LABEL_MERGE_RESOLVED_TO_UPSTREAM}" || true)
count_local_commits_resolved_mixed=$(echo -e "${PROJECT_STATS}" | grep -cwF "${LABEL_MERGE_MIX_LOCAL_UPSTREAM}" || true)

# Aggregated information -- decide which projects to push directly vs. pass through code review.
# shellcheck disable=SC2034 # shellcheck doesn't understand that the variable is resolve via bash's "${!var}" logic
projects_merge_local_equals_upstream="$(echo -e "${PROJECT_STATS}" | grep -wvFe "${LABEL_FAILURE}" | grep -wFe "${LABEL_MERGE_LOCAL_EQUALS_UPSTREAM}" | cut -d\; -f1 || true)"
# shellcheck disable=SC2034
projects_merge_no_news_upstream="$(echo -e "${PROJECT_STATS}" | grep -wvFe "${LABEL_FAILURE}" | grep -wFe "${LABEL_MERGE_HAS_NO_CONFLICTS}" | grep -wFe "${LABEL_MERGE_RESOLVED_TO_LOCAL}" | cut -d\; -f1 || true)"
# shellcheck disable=SC2034
projects_merge_change_without_conflict="$(echo -e "${PROJECT_STATS}" | grep -wvFe "${LABEL_FAILURE}" | grep -vwFe "${LABEL_MERGE_RESOLVED_TO_LOCAL}" | grep -wFe "${LABEL_MERGE_HAS_NO_CONFLICTS}" | cut -d\; -f1 || true)"
# In conflict repos also include "failure" repos: Maybe the merge is just not resolved locally.
# shellcheck disable=SC2034
projects_merge_change_with_conflict="$(echo -e "${PROJECT_STATS}" | grep -wFe "${LABEL_MERGE_HAS_CONFLICTS}" | cut -d\; -f1 || true)"

echo ""
echo "### PROJECTS SUMMARY"
echo "* Projects with failures (excluding open merges): ${count_non_conflict_failures}"
echo "* Local commits that are already on Gerrit:       ${count_already_on_gerrit}"
echo "* Unchanged vs. changed projects:"
echo "    * Unchanged projects total:                       ${count_no_new_commits}"
echo "    * Projects with any sort of diff total:           ${count_local_commits}"
echo "* Changes with vs. without conflicts:"
echo "    * Projects in total with merge conflicts:         ${count_merge_conflicts}"
echo "    * Projects in total with clean auto-merge:        ${count_merge_no_conflicts}"
echo "* Merge resolution:"
echo "    * Project merges resolved to local:               ${count_local_commits_resolved_to_local}"
echo "    * Project merges resolved to upstream:            ${count_local_commits_resolved_to_upstream}"
echo "    * Project merges with mixed resolution:           ${count_local_commits_resolved_mixed}"
echo "* Aggregated summaries:"
echo "    * Projects merges with local==upstream:           $(_count projects_merge_local_equals_upstream)"
echo "        * These are safe to push: Except for some merged histories, nothing happened."
echo "    * Upstream's new changes are already in:          $(_count projects_merge_no_news_upstream)"
echo "        * These are also safe to push: Upstream has new changes, but we have them in already."
echo "    * Changes but without conflict:                   $(_count projects_merge_change_without_conflict)"
echo "    * Changes with conflict:                          $(_count projects_merge_change_with_conflict)"

# Go for pushing! Uncomment the lines below to actually push/submit something.
# push_bypass_review projects_merge_local_equals_upstream "${REVIEW_TOPIC}-local-equals-upstream"
# push_bypass_review projects_merge_no_news_upstream "${REVIEW_TOPIC}-no-news-upstream"
# push_for_review projects_merge_change_without_conflict "${REVIEW_TOPIC}-change-no-conflict"
# push_for_review projects_merge_change_with_conflict "${REVIEW_TOPIC}-change-with-conflict"

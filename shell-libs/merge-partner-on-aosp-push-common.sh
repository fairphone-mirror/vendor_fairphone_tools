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

export LABEL_FAILURE="failure" # generic tag for unexpected states. Check the logs.
export LABEL_MERGE_ONGOING="merge_ongoing"
export LABEL_NO_NEW_COMMITS="no_new_commits"
export LABEL_ALREADY_ON_GERRIT=local_already_on_gerrit
export LABEL_PARENT_1_IS_TARGET_BRANCH="parent_1_is_target_branch"
export LABEL_MERGE_LOCAL_EQUALS_UPSTREAM="merge_local_equals_upstream"
export LABEL_NEW_COMMITS="new_commits"
export LABEL_MERGE_HAS_CONFLICTS="merge_conflicts"
export LABEL_MERGE_HAS_NO_CONFLICTS="merge_no_conflicts"
export LABEL_MERGE_RESOLVED_TO_LOCAL="merge_resolved_to_local"
export LABEL_MERGE_RESOLVED_TO_UPSTREAM="merge_resolved_to_upstream"
export LABEL_MERGE_MIX_LOCAL_UPSTREAM="merge_mix_local_upstream"

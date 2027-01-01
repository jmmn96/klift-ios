#!/bin/zsh
# Xcode Cloud runs this after it clones the repo, before the workflow's Build action. A test that fails stops the build.
# The tests run here and not in a Test action: that one has no source code, and some tests read files of the repo.
set -euo pipefail
swift test --package-path "${0:A:h}/../KliftKit"

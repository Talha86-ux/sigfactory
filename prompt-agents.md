# Check a push to main

Use this check to find the first successful CI run that includes your
commit. It covers CI only. Keep any separate measurements the change needs.

One run on main can run while one waits. A new push replaces the waiting
run. If your run was replaced, the next successful run can cover your push.
Use the commit you pushed after rebasing. Run this from the repository in Bash.

```bash
commit=$(git rev-parse HEAD)
git fetch origin main &&
gh run list --workflow CI --branch main --status success --limit 100 \
  --json databaseId,headSha,updatedAt \
  --jq 'sort_by(.updatedAt)[] | [.databaseId, .headSha] | @tsv' |
while read -r run head; do
  git rev-list --first-parent origin/main | grep -Fx "$head" >/dev/null || continue
  git rev-list --first-parent "$head" | grep -Fx "$commit" >/dev/null || continue
  gh run view "$run" --json url,jobs --jq '.url, (.jobs[] | [.name, .conclusion] | @tsv)'
  break
done
```

Check that test, collection, types and scarp all passed. Record the run
and your commit together. If there is no match, check for a failed run
and inspect its jobs. If CI is still running, repeat the check when it
finishes. Increase the limit for an older push. If your commit disappeared
from the first-parent history of main, stop and report the change in history.

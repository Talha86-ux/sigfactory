# Try sigfactory on your app

sigfactory is checked on a few public Rails applications (see [the target applications](goals.md#target-applications)).
Each other app shows new cases: a feature it does not cover, a false positive, or a command that fails.
A report from your app helps most when it holds counts and minimal reproductions, and nothing that identifies the app.

The prompt below lets a coding agent do the run and write the report.
It works in a throwaway branch, removes the app's names, and shows you the whole issue before it sends anything.
Give it to your agent in the root of the app.

~~~text
Try sigfactory on this Rails app and help me report the result to https://github.com/meganemura/sigfactory. Follow these steps in order.

1. Keep the app clean.
   - Make a new git worktree or a throwaway branch. Do not change the main working tree.
   - Do not commit or push anything in this app.

2. Install and run.
   - `bundle add sigfactory --group development --require false`
   - If the app has an `rbs_collection.yaml`, run `bundle exec rbs collection install`. If it has none, add none: sigfactory needs no collection.
   - `bundle exec sigfactory init`
   - `bundle exec sigfactory check --json > /tmp/sigfactory-check.json`
   - `bundle exec sigfactory untyped` and `bundle exec sigfactory unchecked`
   - Time each command. If a command fails, keep the full error and backtrace, and continue with the next step when you can.

3. Collect the facts.
   - Versions: Ruby, Rails, database adapter, sigfactory, and scarp or Steep.
   - Size: the count of models and of Ruby files under `app/`.
   - Counts: diagnostics by id, untyped calls, unchecked calls.
   - Read each diagnostic. Sort it into one of three kinds: a real bug in the app, a false positive (correct code that sigfactory or Steep refuses), or unclear. Say why for each false positive.

4. Remove what identifies the app.
   - Keep: the names of Ruby, Rails, gems, and sigfactory itself, and the diagnostic ids.
   - Replace: the app's class, model, table, column, method, and file names with invented names (`Model1`, `column_a`, `app/models/model1.rb`). Use the same invented name for the same real name.
   - Remove: paths outside the app, host names, user names, credentials, environment values, schema dumps, and the app's own code.
   - For each false positive, write a minimal reproduction with invented names: a migration, a model, and the call that is refused. Check that it still shows the same diagnostic when you can.
   - Do not report a real bug of the app in this issue.

5. Ask me before you send anything.
   - Show me the whole issue text exactly as it would be sent.
   - List each kind of thing you replaced or removed.
   - Wait for my explicit OK. If I say no, stop and give me the text only.

6. Send.
   - With my OK, open an issue with the "Tried on my app" template: `gh issue create --repo meganemura/sigfactory --template "Tried on my app"`. Without `gh`, give me the text and this link: https://github.com/meganemura/sigfactory/issues/new?template=tried-on-my-app.md
   - Put one false positive in each issue when they have different causes.

7. Clean up.
   - Remove the worktree or the branch, and tell me which files the run wrote.
~~~

To run it by hand, follow [Quick start](../README.md#quick-start) and fill in the "Tried on my app" issue form.
A false positive with a minimal reproduction can go in a "False positive or miss" issue of its own.

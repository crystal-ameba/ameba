# AGENTS.md

Guidance for AI coding agents working **in** the Ameba repository.
For the human contribution workflow (forking, PRs, code of conduct), see
[CONTRIBUTING.md](CONTRIBUTING.md). This file covers the codebase map,
invariants, and the rule-authoring loop.

## Project at a glance

- Ameba is a static analysis / code-style linter for the
  [Crystal](https://crystal-lang.org) language, distributed as a shard and a
  CLI binary.
- The Crystal version requirement lives in `shard.yml`; there are no runtime
  dependencies.
- Entry points:
  - `src/cli.cr` -> `src/ameba/cli/cmd.cr` - the `ameba` binary.
  - `src/json-schema-builder.cr` - regenerates `.ameba.yml.schema.json`.
  - `src/ameba.cr` - library entry point and the main `require` graph.

## Commands

| Command | What it does |
| --- | --- |
| `make` / `make build` | Builds `bin/ameba` via `shards build ameba`. |
| `make spec` | Runs the whole spec suite: `crystal spec --order random`. |
| `make lint` | Builds `bin/ameba`, then runs Ameba on its own codebase. |
| `make test` | `make spec` + `make lint`. Run this before finishing any change. |
| `make json-schema` | Regenerates `.ameba.yml.schema.json`. |
| `make docs` | Builds API docs into `docs/` (not committed). |
| `make clean` | Removes `bin/ameba` and `docs/`. |

Useful narrower commands:

```sh
crystal spec spec/ameba/rule/lint/rand_zero_spec.cr
crystal spec spec/ameba/rule/lint/rand_zero_spec.cr:12   # single example
bin/ameba src/ameba/rule/lint/rand_zero.cr               # lint one file
bin/ameba --only Lint/RandZero                           # lint with one rule
bin/ameba --describe Lint/RandZero                       # explain a rule
bin/ameba --rules                                        # list all rules
bin/ameba path/to/file.cr:3:5                            # explain an issue
```

## Repository map

| Path | Responsibility |
| --- | --- |
| `src/ameba/cli/cmd.cr` | Argument parsing, config selection, exit codes. |
| `src/ameba/config.cr`, `config/loader.cr`, `config/rule_config.cr` | YAML config loading and the `properties` DSL for rules. |
| `src/ameba/runner.cr` | Inspects sources, runs rules, applies autocorrections, detects correction loops. |
| `src/ameba/source.cr`, `source/corrector.cr`, `source/rewriter.cr` | Source code, AST, lines, reported issues, and text edits. |
| `src/ameba/rule/base.cr` | `Rule::Base`: naming, `properties`, `issue_for`, docs metadata. |
| `src/ameba/rule/<group>/*.cr` | The rules themselves, grouped by category. |
| `src/ameba/ast/` | Visitors, scope/liveness/reaching-definition analysis, AST helpers. |
| `src/ameba/formatter/` | Output formats (`progress`, `json`, `github-actions`, ...). |
| `src/ameba/presenter/` | Output for `--rules`, `--rule-versions`, and `--describe`. |
| `src/ameba/json_schema/` | Builder for `.ameba.yml.schema.json`. |
| `src/ameba/spec/` | Test helpers shipped with the shard (`expect_issue`, etc.). |
| `src/contrib/read_type_doc.cr` | Compile-time extractor for rule doc comments. |
| `spec/` | Specs; mirrors `src/` paths. |

### How a run works

1. `Ameba::CLI` parses arguments and builds an `Ameba::Config`.
2. `Ameba::Runner` parses every `Ameba::Source` and runs enabled rules.
   `Lint/Syntax` always runs first; `Lint/UnneededDisableDirective`
   runs last when applicable.
3. A rule's `#test(source)` either walks the AST with a visitor, or is called
   per node as `#test(source, node)` by `AST::NodeVisitor`.
4. Rules call `issue_for`; issues may carry a correction block.
5. The formatter renders the result, and `--fix` asks the runner to apply
   corrections and re-inspect until stable.

## Adding a rule

Rules are grouped under `src/ameba/rule/<group>/`. The source tree uses the
`Documentation`, `Layout`, `Lint`, `Metrics`, `Naming`, `Performance`,
`Style`, and `Typing` groups; a spec asserts this set (plus the test-only
`Ameba` group contributed by `DummyRule` in `spec_helper.cr`).

### 1. Create the rule file

`src/ameba/rule/<group>/<snake_case_name>.cr`:

```crystal
module Ameba::Rule::Lint
  # User-facing documentation. It is rendered by `ameba --describe` and in the
  # generated API docs, so explain the problem, show bad and good code, and
  # finish with a YAML configuration example.
  #
  # For example:
  #
  # ```
  # foo(1)
  # ```
  #
  # Should be written as:
  #
  # ```
  # foo
  # ```
  #
  # YAML configuration example:
  #
  # ```
  # Lint/MyRule:
  #   Enabled: true
  # ```
  class MyRule < Base
    properties do
      since_version "1.8.0" # first release that ships this rule
      description "Disallows calling `foo` with a single argument"
    end

    MSG = "Avoid calling `foo` with a single argument"

    def test(source, node : Crystal::Call)
      return unless node.name == "foo" && node.args.size == 1

      issue_for(node, MSG)
    end
  end
end
```

Keep the module path and file path aligned: the rule name
(`Lint/MyRule`) is derived from the module path, and `Rule.rules`
only finds subclasses through the automatic `require "./ameba/rule/**"`.
**Do not add manual requires.**

Use the version from `shard.yml` without the `-dev` suffix for `since_version`
(`1.8.0-dev` means a new rule targets `1.8.0`). If it's a patch version, use
the next minor one instead (`1.8.1-dev` means `1.9.0`).

### 2. Pick the test entry point

- Default: `def test(source)` uses `AST::NodeVisitor`, which calls
  `test(source, node)` only for node types listed in
  `AST::NodeVisitor::NODES`.
- If you need a node type that is not listed, or token/AST analysis, override
  `test(source)` and use (or add) a visitor in `src/ameba/ast/visitors/`.
  Existing visitors such as `AST::ScopeVisitor` already pass scope context.
- Extra instance variables holding analysis state must be marked
  `@[YAML::Field(ignore: true)]`, otherwise they are treated as rule config.

### 3. Report issues

`issue_for` is a thin wrapper over `Source#add_issue` and accepts a node, a
token, a location, or line/column tuples:

```crystal
issue_for(node, "message")
issue_for(node, "message", prefer_name_location: true) # highlight the name
issue_for(location, end_location, "message")
issue_for({1, 1}, "message")
```

Add a correction block to make the issue correctable (`[Correctable]`):

```crystal
issue_for(node, MSG) do |corrector|
  corrector.replace(node, "replacement")
  # also: remove, insert_before, insert_after, wrap
end
```

Corrections must produce parsable code and must converge; the runner drops
corrections that break syntax. On an infinite correction loop it goes back to
the original code and reports the loop as an issue of the rules involved.

### 4. Rule properties

`properties do ... end` defines YAML-configurable properties. Property types
are inferred from the default value; use `as:` to widen one (for example
`description nil, as: String?`).

Every rule also gets the built-in `description`, `since_version`, `enabled`,
`severity`, and `excluded` properties. See `BUILT_IN_PROPERTIES` and
`GROUP_SEVERITY` in `src/ameba/config/rule_config.cr` for their types,
defaults, and the default severity of each group.

Mark a rule deprecated with the annotation and explain why:

```crystal
@[Rule::Deprecated("Use Lint/OtherRule instead")]
class OldRule < Base
  # ...
end
```

### 5. Add the spec

Create `spec/ameba/rule/<group>/<snake_case_name>_spec.cr`:

```crystal
require "../../../spec_helper"

module Ameba::Rule::Lint
  describe MyRule do
    subject = MyRule.new

    it "passes valid code" do
      expect_no_issues subject, <<-CRYSTAL
        foo
        CRYSTAL
    end

    it "reports invalid code" do
      source = expect_issue subject, <<-CRYSTAL
        foo(1)
        # ^^^^ error: Avoid calling `foo` with a single argument
        CRYSTAL

      expect_no_corrections source
    end
  end
end
```

Annotation rules:

- Carets must line up with the reported start/end columns. For issues starting
  at column 1 or 2, the `# ` prefix covers these columns, so the carets start
  at column 3 (`foo(1)` is annotated with `# ^^^^`).
- Every annotation uses `error:`, even for `Warning`/`Convention` rules.
- Use `[...]` to abbreviate a message, and `%{name}`, `^{name}`,
  `_{name}` placeholders when iterating over variable-length inputs.
- Use `# ^{} error: ...` for an issue on a blank line.
- Use `expect_no_corrections source` when an issue is not correctable.

## Conventions and invariants

- Ameba lints itself: `make lint` must pass. `.ameba.yml` turns on extra
  rules (`Lint/Typos`, `Style/CallParentheses`, `Style/Elsif`) and lists
  DSL/spec-helper exclusions. New spec helpers may need an exclusion there.
- Match the style of the surrounding code; `.editorconfig` uses 2 spaces, LF,
  and a trailing newline.
- `./bin/ameba --fix <paths>` autocorrects. Avoid running it blindly over the
  whole repository in the middle of an unrelated change.
- Every existing rule has a doc comment: it feeds `--describe`, the explain
  formatter, and the docs site.
- Generated or ignored artifacts are **not** committed: `lib/`,
  `shard.lock`, `bin/ameba`, `docs/`.

## Generated files and CI

- `.ameba.yml.schema.json` is generated. After adding/removing a rule or
  changing rule properties, run `make json-schema` and commit the result.
  The "Compare JSON Schema" workflow only shows the differences in its log,
  without failing the PR; on `master` the schema is regenerated automatically.
- API docs are built with `make docs` and deployed by the docs workflow.
- `typos` checks spelling across the repo; see `.typos.toml` for ignores.
  It is part of CI but not part of `make test`. Without the `typos` binary the
  `Lint/Typos` spec is reported as pending instead of failing.
- CI (`.github/workflows/ci.yml`) runs `make spec`, `make build`, and
  `make lint` across the OS and Crystal versions listed in that workflow.

## Gotchas

- `Lint/Syntax` and `Lint/UnneededDisableDirective` are special-cased and
  run outside the normal rule list.
- Abstract rule bases (for example `Performance::Base`) are excluded from
  `Rule.rules`. `Performance::Base` also skips spec files.
- Rule equality/hash is based on the rule name.
- Issues can be disabled inline with `# ameba:disable Rule/Name`; the disable
  directive rules validate those comments.
- If a rule needs macro-generated code, check `AST::MacroCodeScanner` and the
  `Category::Macro` node-visitor skip option before inventing a new mechanism.

## Definition of done

- [ ] Rule file under the right group, with a doc comment and `since_version`.
- [ ] Matching spec under `spec/ameba/rule/<group>/`.
- [ ] Positive and negative cases, plus correction assertions if applicable.
- [ ] `make json-schema` run if properties/rules changed.
- [ ] `make test` passes.

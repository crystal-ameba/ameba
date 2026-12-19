module Ameba
  # Represents a runner for inspecting source files.
  # Holds a list of rules to do inspection based on,
  # list of sources to run inspection on and a formatter
  # to prepare a report.
  #
  # ```
  # config = Ameba::Config.load
  # runner = Ameba::Runner.new(config)
  # runner.run.success? # => true or false
  # ```
  class Runner
    # An error indicating that the inspection loop got stuck correcting
    # issues back and forth. It isn't raised anymore, as such a loop gets
    # reported as an issue on the affected source.
    @[Deprecated("Infinite correction loops are reported as issues instead")]
    class InfiniteCorrectionLoopError < RuntimeError
      def initialize(path, issues_by_iteration, loop_start = -1)
        root_cause =
          issues_by_iteration[loop_start..-1]
            .join(" -> ", &.map(&.rule.name).uniq!.join(", "))

        message =
          "Infinite loop in #{path} caused by #{root_cause}"

        super message
      end
    end

    # Keeps the crashes found on a source across the inspection passes,
    # as the corrections might remove their cause.
    private class CrashLog
      # The crashes found among the issues, of the corrections and of a file
      # which couldn't be read, by rule and original message, each group from
      # a single pass. See `#keep`.
      @issue_crashes = {} of {String, String} => Array(Issue)

      # The crashes of the first pass, the only ones located in the original code.
      @first_pass_crashes : Hash({String, String}, Array(Issue))?

      # Whether the source went back to the original code. See `#revert`.
      @reverted = false

      # The latest crash of each rule. A rule raises at most once per pass,
      # but the message might differ between the passes.
      @rule_crashes = {} of Rule::Base => String

      # The failures of processing the source as a whole, under each of their rules.
      @failures = [] of {Rule::Base, String}

      # Adds an exception raised by a *rule*.
      def add_rule_crash(rule, ex : Exception) : Nil
        @rule_crashes[rule] = "Rule raised an exception: #{ex.message} (#{ex.class})"
      end

      # Adds a failure described by the *message*, reported under each of the *rules*.
      def add_failure(rules, message : String) : Nil
        rules.each do |rule|
          @failures << {rule, message}
        end
      end

      # Adds the crashes among the *issues* of an inspection pass, grouped by
      # rule and original message, since the message of a crashed correction
      # includes the one of its exception, which might differ between the passes.
      #
      # As locations shift along with the corrections, such a group is taken for
      # the same crashes across the passes, keeping it from the pass with the most
      # of them, or the latest one on a tie.
      def keep(issues) : Nil
        crashes = issues
          .select(&.crashed?)
          .group_by { |issue| {issue.rule.name, issue.original_message} }

        @first_pass_crashes ||= crashes

        crashes.each do |key, same_crashes|
          if same_crashes.size >= (@issue_crashes[key]?.try(&.size) || 0)
            @issue_crashes[key] = same_crashes
          end
        end
      end

      # Forgets the crashes found after the first pass, as the source went back
      # to the original code, which their locations might not be within.
      def revert : Nil
        @issue_crashes = @first_pass_crashes || @issue_crashes.class.new
        @reverted = true
      end

      # Replaces the crashes among the issues of the *source* with all the ones kept.
      def report(source) : Nil
        keep(source.issues)

        crashes = @issue_crashes.values.flatten

        source.issues.reject!(&.crashed?)
        drop_reinspected_issues(source, crashes) if @reverted
        source.issues.concat(crashes)

        @rule_crashes.each do |rule, message|
          source.add_crash_issue(rule, message)
        end

        @failures.each do |rule, message|
          source.add_crash_issue(rule, message)
        end
      end

      # Drops the issues of the *crashes*, found again in the original code once
      # the source went back to it, still with the means of correcting them.
      #
      # Both are located in the original code, so they're matched by rule,
      # location, and the original message of the crash.
      private def drop_reinspected_issues(source, crashes) : Nil
        crashed_issues = crashes.to_set do |crash|
          issue_key(crash, crash.original_message)
        end

        source.issues.reject! do |issue|
          issue_key(issue, issue.message).in?(crashed_issues)
        end
      end

      private def issue_key(issue, message)
        location = issue.location

        {
          issue.rule.name,
          location.try(&.line_number),
          location.try(&.column_number),
          message,
        }
      end
    end

    # A list of rules to do inspection based on.
    @rules : Array(Rule::Base)

    # Project root path.
    getter root : Path

    # A list of sources to run inspection on.
    getter sources : Array(Source)

    # A level of severity to be reported.
    @severity : Severity

    # A formatter to prepare report.
    @formatter : Formatter::BaseFormatter

    # A syntax rule which always inspects a source first
    @syntax_rule = Rule::Lint::Syntax.new

    # Checks for unneeded disable directives. Always inspects a source last
    @unneeded_disable_directive_rule : Rule::Lint::UnneededDisableDirective?

    # Returns `true` if correctable issues should be autocorrected.
    private getter? autocorrect : Bool

    # Returns an ameba version up to which the rules should be run.
    property version : SemanticVersion?

    # Instantiates a runner using a `config`.
    #
    # ```
    # config = Ameba::Config.load
    # config.files = files
    # config.formatter = formatter
    #
    # runner = Ameba::Runner.new(config)
    # ```
    def initialize(config : Config)
      initialize(
        config.rules,
        config.sources,
        config.formatter,
        config.severity,
        config.autocorrect?,
        config.version,
        config.root,
      )
    end

    protected def initialize(rules, sources, @formatter, @severity, @autocorrect = false, @version = nil, @root = Path[Dir.current])
      @sources = sources.sort_by(&.path)
      @rules =
        rules.select(&->rule_runnable?(Rule::Base))
      @unneeded_disable_directive_rule =
        rules.find(&.class.==(Rule::Lint::UnneededDisableDirective))
          .as?(Rule::Lint::UnneededDisableDirective)
    end

    protected def rule_runnable?(rule)
      rule.enabled? && !rule.special? &&
        rule_satisfies_severity?(rule, @severity) &&
        rule_satisfies_version?(rule, @version)
    end

    protected def rule_satisfies_severity?(rule, severity)
      rule.severity <= severity
    end

    protected def rule_satisfies_version?(rule, version)
      !version || !(since_version = rule.since_version) ||
        since_version <= version
    end

    # Performs the inspection. Iterates through all sources and tests them using
    # list of rules. If a specific rule fails on a specific source, it adds
    # an issue to that source.
    #
    # This action also notifies formatter when inspection is started/finished,
    # and when a specific source started/finished to be inspected.
    #
    # ```
    # runner = Ameba::Runner.new(config)
    # runner.run # => returns runner again
    # ```
    def run
      @formatter.started(@sources)

      channels = @sources.map { Channel(Exception?).new }
      @sources.zip(channels).each do |source, channel|
        spawn do
          run_source(source)
        rescue ex
          channel.send(ex)
        else
          channel.send(nil)
        end
      end

      # Let the other sources finish first, as they might get corrected on disk
      channels.compact_map(&.receive).first?.try { |ex| raise ex }

      self
    ensure
      @formatter.finished(@sources)
    end

    private def run_source(source) : Nil
      @formatter.source_started(source)

      # This variable is a 2D array used to track corrected issues after each
      # inspection iteration. This is used to output meaningful infinite loop
      # error message, and to choose the rules to report such a loop under.
      corrected_issues = [] of Array(Issue)

      crashes = CrashLog.new

      original_code = source.code

      # When running with --fix, we need to inspect the source until no more
      # corrections are made (because automatic corrections can introduce new
      # issues). In the normal case the loop is only executed once.
      looping_issues = loop_unless_infinite(source, corrected_issues) do
        break unless inspect_source(source, crashes)
        break unless autocorrect?

        applied_issues = source.correct_safely!
        break unless applied_issues

        # The issues that couldn't be corrected will be found again so we
        # only keep the corrected ones in order to avoid duplicate reporting.
        corrected_issues << applied_issues.map(&.as_corrected)
        crashes.keep(source.issues)

        source.issues.clear
      end

      case
      when looping_issues
        # Each of the rules going in circles is to blame as much as the others
        looping_rules = looping_issues.flat_map(&.map(&.rule)).uniq!
        message = infinite_loop_message(source, looping_issues)

        report_failure(source, original_code, crashes, looping_rules, message)
      when message = write_corrected_code(source, corrected_issues)
        # Like failing to read the file, it isn't about any rule in particular
        report_failure(source, original_code, crashes, {@syntax_rule}, message)
      else
        source.issues[0, 0] = corrected_issues.flatten
      end

      crashes.report(source)
    ensure
      source.issues.sort_by! do |issue|
        {
          issue.location.try(&.line_number) || 0,
          issue.location.try(&.column_number) || 0,
        }
      end
      source.clear_tokens
      @formatter.source_finished(source)
    end

    # Explains an issue at a specified *location*, and returns it.
    #
    # Runner should perform inspection before doing the explain.
    # This is necessary to be able to find the issue at a specified location.
    #
    # ```
    # runner = Ameba::Runner.new(config)
    # runner.run
    # runner.explain(Crystal::Location.new(file, line, column))
    # ```
    def explain(location, output = STDOUT) : Issue?
      Formatter::ExplainFormatter.new(output, location).explain_issue(@sources)
    end

    # Indicates whether the last inspection successful or not.
    # It returns `true` if no issues are left, `false` otherwise.
    #
    # ```
    # runner = Ameba::Runner.new(config)
    # runner.run
    # runner.success? # => true or false
    # ```
    def success?
      @sources.all?(&.valid?)
    end

    # Indicates whether any rule or correction raised an exception, corrections
    # got stuck in a loop, or a file couldn't be read or written during the last
    # inspection.
    #
    # ```
    # runner = Ameba::Runner.new(config)
    # runner.run
    # runner.crashed? # => true or false
    # ```
    def crashed?
      @sources.any?(&.issues.any?(&.crashed?))
    end

    private MAX_ITERATIONS = 200

    # Runs the block until it breaks out, which returns `nil`, or until it gets
    # stuck, which returns the issues corrected by each iteration going in circles.
    private def loop_unless_infinite(source, corrected_issues, &) : Array(Array(Issue))?
      # Keep track of the state of the source. If a rule modifies the source
      # and another rule undoes it producing identical source we have an
      # infinite loop.
      processed_sources = [] of UInt64

      # It is possible for a rule to keep adding indefinitely to a file,
      # making it bigger and bigger. If the inspection loop runs for an
      # excessively high number of iterations, this is likely happening.
      iterations = 0

      loop do
        checksum = source.code.hash

        if loop_start = processed_sources.index(checksum)
          return corrected_issues[loop_start..]
        end
        processed_sources << checksum

        if (iterations += 1) > MAX_ITERATIONS
          return corrected_issues.last(1)
        end

        yield
      end
    end

    private def infinite_loop_message(source, issues_by_iteration)
      root_cause =
        issues_by_iteration.join(" -> ", &.map(&.rule.name).uniq!.join(", "))

      "Infinite loop in #{source.path} caused by #{root_cause}"
    end

    # Inspects the source, returning `false` if it has syntax errors, or the
    # parser raised, in which case there's nothing to inspect or correct.
    # The exceptions raised by the rules are added to *crashes*.
    private def inspect_source(source, crashes) : Bool
      # The other rules would only raise the same, once they get to the AST
      return false if report_exception(crashes, @syntax_rule) { @syntax_rule.test(source) }
      return false unless source.valid?

      excluded_rules = Set(String).new

      @rules.each do |rule|
        if rule.excluded?(source, root)
          excluded_rules << rule.name
          next
        end
        # Whether its directives are needed is unknown if the rule hasn't finished
        if report_exception(crashes, rule) { rule.test(source) }
          excluded_rules << rule.name
        end
      end

      check_unneeded_directives(source, excluded_rules, crashes)

      true
    end

    # Writes the corrected code to the file, unless nothing got corrected.
    # Returns a message describing the failure if that didn't work out.
    private def write_corrected_code(source, corrected_issues) : String?
      if corrected_issues.present?
        File.write(source.path, source.code)
      end
      nil
    rescue ex
      "Could not write the corrected code: #{ex.message}"
    end

    # Goes back to the original code, so that nothing gets reported as corrected,
    # and reports the failure under each of the *rules*, along with the issues
    # of that code.
    private def report_failure(source, original_code, crashes, rules, message) : Nil
      source.revert_to(original_code)
      crashes.revert

      inspect_source(source, crashes)

      crashes.add_failure(rules, message)
    end

    private def check_unneeded_directives(source, excluded_rules, crashes)
      return unless rule = @unneeded_disable_directive_rule
      return unless rule.enabled?
      return if rule.excluded?(source, root)

      report_exception(crashes, rule) { rule.test(source, excluded_rules) }
    end

    # Adds an exception raised by a *rule* to *crashes*, to be reported as
    # an issue, so that it fails the run without stopping the other rules
    # and sources from being inspected. Returns `true` if that happened.
    private def report_exception(crashes, rule, &) : Bool
      yield
      false
    rescue ex
      crashes.add_rule_crash(rule, ex)
      true
    end
  end
end

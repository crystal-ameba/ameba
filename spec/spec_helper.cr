require "spec"
require "../src/ameba"
require "../src/ameba/spec/support"

module Ameba
  # Dummy Rule which does nothing.
  class DummyRule < Rule::Base
    properties do
      description "Dummy rule that does nothing"
      dummy true
    end

    def test(source)
    end
  end

  # A formatter failing for the source with a given path.
  class RaisingFormatter < Formatter::BaseFormatter
    property failing_path = ""

    def source_started(source : Source) : Nil
      raise "formatter went wrong" if source.path.to_s == failing_path
    end
  end

  # A rule correcting `foo` to `bar`, and `bar` to code which doesn't parse.
  class BreakingCorrectionRule < Rule::Base
    properties do
      description "Corrects code into invalid syntax"
      enabled false
    end

    def test(source)
      case
      when source.code.includes?("foo")
        source.add_issue(self, {1, 1}, {1, 3}, "foo") { |corrector| corrector.replace({1, 1}, {1, 3}, "bar") }
      when source.code.includes?("bar")
        source.add_issue(self, {1, 1}, {1, 3}, "bar") { |corrector| corrector.replace({1, 1}, {1, 3}, "bar)") }
      end
    end
  end

  # A rule whose corrections for `x = 1\n2` only break the syntax when combined.
  class IncompatibleCorrectionsRule < Rule::Base
    properties do
      description "Corrects code into invalid syntax by combining corrections"
      enabled false
    end

    def test(source)
      return unless source.code == "x = 1\n2\n"

      source.add_issue(self, {1, 1}, {1, 5}, "continue") { |corrector| corrector.insert_after({1, 5}, " +") }
      source.add_issue(self, {2, 1}, {2, 1}, "remove") { |corrector| corrector.remove({2, 1}, {2, 1}) }
    end
  end

  # A rule whose correction doesn't change anything.
  class UselessCorrectionRule < Rule::Base
    properties do
      description "Corrects code into the same code"
      enabled false
    end

    def test(source)
      source.add_issue(self, {1, 1}, {1, 1}, "useless") { |_| }
    end
  end

  # Adds an issue marked as corrected, and a correctable one which is not.
  def self.add_correctable_issues(source)
    source.add_issue(DummyRule.new, {1, 1}, {1, 1}, "fixed one") { |_| }
    source.issues[-1] = source.issues[-1].as_corrected
    source.add_issue(DummyRule.new, {1, 2}, {1, 2}, "left one") { |_| }
  end

  # Deprecated Rule which does nothing.
  @[Rule::Deprecated("This rule is deprecated")]
  class DeprecatedRule < Rule::Base
    properties do
      description "Deprecated rule"
    end
  end

  class NamedRule < Rule::Base
    properties do
      description "A rule with a custom name"
    end

    def self.name
      "BreakingRule"
    end
  end

  class VersionedRule < Rule::Base
    properties do
      since_version "1.5.0"
      description "Rule with a custom version"
    end

    def test(source)
      issue_for({1, 1}, "This rule always adds an error")
    end
  end

  # Rule extended description
  class ErrorRule < Rule::Base
    properties do
      description "Always adds an error"
      message "This rule always adds an error"
      line_number 1
      column_number 1
    end

    def test(source)
      issue_for({line_number, column_number}, message)
    end
  end

  class ScopeRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter scopes = [] of AST::Scope

    properties do
      description "Internal rule to test scopes"
    end

    def test(source, node : Crystal::VisibilityModifier, scope : AST::Scope)
    end

    def test(source, node : Crystal::ASTNode, scope : AST::Scope)
      @scopes << scope
    end
  end

  class SelfCallsRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter call_queue = {} of AST::Scope => Array(Crystal::Call)

    properties do
      description "Internal rule to test calls to `self` in scopes"
    end

    def test(source, node : Crystal::Call, scope : AST::Scope)
      @call_queue[scope] ||= [] of Crystal::Call
      @call_queue[scope] << node
    end
  end

  class ElseIfRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter ifs = [] of {Crystal::If, Array(Crystal::If)?}

    properties do
      description "Internal rule to test else if branches"
    end

    def test(source, node : Crystal::If, ifs : Array(Crystal::If)? = nil)
      @ifs << {node, ifs}
    end
  end

  class FlowExpressionRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter expressions = [] of AST::FlowExpression

    properties do
      description "Internal rule to test flow expressions"
    end

    def test(source, node, flow_expression : AST::FlowExpression)
      @expressions << flow_expression
    end
  end

  class RedundantControlExpressionRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter nodes = [] of Crystal::ASTNode

    @[YAML::Field(ignore: true)]
    getter operands = [] of Bool

    properties do
      description "Internal rule to test redundant control expressions"
    end

    def test(source, node, visitor : AST::RedundantControlExpressionVisitor, operand : Bool)
      nodes << node
      operands << operand
    end
  end

  class ImplicitReturnRule < Rule::Base
    @[YAML::Field(ignore: true)]
    getter unused_expressions = [] of Crystal::ASTNode

    @[YAML::Field(ignore: true)]
    getter macro_flags = [] of Bool

    properties do
      description "Internal rule to test implicit returns"
    end

    def test(source, node, in_macro : Bool)
      @unused_expressions << node
      @macro_flags << in_macro
    end
  end

  # A rule that always raises an error
  class RaiseRule < Rule::Base
    property? should_raise = false

    # Makes it raise only for the code including the given string.
    property raise_for : String?

    # Makes the message of the exception differ along with the code.
    property? varying_message = false

    properties do
      description "Internal rule that always raises"
    end

    def test(source)
      return unless should_raise?
      return if (raise_for = @raise_for) && !source.code.includes?(raise_for)

      message = "something went wrong"
      message += " with #{source.code.bytesize} bytes" if varying_message?

      raise message
    end
  end

  # A rule that adds an issue, and raises afterwards,
  # for the code including `MARKER` only.
  class IssueThenRaiseRule < Rule::Base
    MARKER = "issue" + "_then_raise"

    properties do
      description "Internal rule that adds an issue and raises"
    end

    def test(source)
      return unless source.code.includes?(MARKER)

      issue_for({1, 1}, "Issue before raising")
      raise "something went wrong"
    end
  end

  # A source whose parser raises an unexpected exception
  # for the code including `MARKER`.
  class ParserCrashingSource < Source
    MARKER = "parser" + "_crash"

    private def parse(code) : Crystal::ASTNode
      raise IndexError.new("Parser went wrong") if code.includes?(MARKER)
      super
    end
  end

  # A rule whose correction raises for each line including `foo`.
  class RaisingCorrectionRule < Rule::Base
    # Makes it raise for the lines including the given string instead.
    property raise_for = "foo"

    # Makes the message of the exception differ along with the code.
    property? varying_message = false

    properties do
      description "Internal rule with a correction that raises"
      enabled false
    end

    def test(source)
      source.lines.each_with_index(1) do |line, line_number|
        next unless line.includes?(raise_for)

        message = "Correction went wrong"
        message += " with #{source.code.bytesize} bytes" if varying_message?

        source.add_issue(self, {line_number, 1}, {line_number, 3}, "foo") do
          raise IndexError.new(message)
        end
      end
    end
  end

  class PerfRule < Rule::Performance::Base
    properties do
      description "Sample performance rule"
    end

    def test(source)
      issue_for({1, 1}, "Poor performance")
    end
  end

  class SecurityRule < Rule::Security::Base
    properties do
      description "Sample security rule"
    end

    def test(source, node : Crystal::Call, scope : AST::Scope)
      issue_for(node, node.name)
    end
  end

  class AtoAA < Rule::Base
    include AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef | Crystal::ModuleDef)
      return unless name = node_source(node.name, source.lines)
      return unless name.includes?("A")

      issue_for(node.name, message: "A to AA") do |corrector|
        corrector.replace(node.name, name.sub("A", "AA"))
      end
    end
  end

  class AtoB < Rule::Base
    include AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef | Crystal::ModuleDef)
      return unless name = node_source(node.name, source.lines)
      return unless name.includes?("A")

      issue_for(node.name, message: "A to B") do |corrector|
        corrector.replace(node.name, name.tr("A", "B"))
      end
    end
  end

  class BtoA < Rule::Base
    include AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef | Crystal::ModuleDef)
      return unless name = node_source(node.name, source.lines)
      return unless name.includes?("B")

      issue_for(node.name, message: "B to A") do |corrector|
        corrector.replace(node.name, name.tr("B", "A"))
      end
    end
  end

  class BtoC < Rule::Base
    include AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef | Crystal::ModuleDef)
      return unless name = node_source(node.name, source.lines)
      return unless name.includes?("B")

      issue_for(node.name, message: "B to C") do |corrector|
        corrector.replace(node.name, name.tr("B", "C"))
      end
    end
  end

  class CtoA < Rule::Base
    include AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef | Crystal::ModuleDef)
      return unless name = node_source(node.name, source.lines)
      return unless name.includes?("C")

      issue_for(node.name, message: "C to A") do |corrector|
        corrector.replace(node.name, name.tr("C", "A"))
      end
    end
  end

  class ClassToModule < Ameba::Rule::Base
    include Ameba::AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ClassDef)
      return unless location = node.location

      end_location = location.adjust(column_number: {{ "class".size - 1 }})

      issue_for(location, end_location, message: "class to module") do |corrector|
        corrector.replace(location, end_location, "module")
      end
    end
  end

  class ModuleToClass < Ameba::Rule::Base
    include Ameba::AST::Util

    properties do
      description "This rule is only used to test infinite loop detection"
    end

    def test(source, node : Crystal::ModuleDef)
      return unless location = node.location

      end_location = location.adjust(column_number: {{ "module".size - 1 }})

      issue_for(location, end_location, message: "module to class") do |corrector|
        corrector.replace(location, end_location, "class")
      end
    end
  end

  class DummyFormatter < Formatter::BaseFormatter
    property started_sources : Array(Source)?
    property finished_sources : Array(Source)?
    property started_source : Source?
    property finished_source : Source?

    def started(sources)
      @started_sources = sources
    end

    def source_started(source : Source)
      @started_source = source
    end

    def source_finished(source : Source)
      @finished_source = source
    end

    def finished(sources)
      @finished_sources = sources
    end
  end

  class TestNodeVisitor < Crystal::Visitor
    NODES = {
      Crystal::NilLiteral,
      Crystal::Var,
      Crystal::Assign,
      Crystal::OpAssign,
      Crystal::MultiAssign,
      Crystal::Block,
      Crystal::Macro,
      Crystal::Def,
      Crystal::If,
      Crystal::While,
      Crystal::MacroLiteral,
      Crystal::Expressions,
      Crystal::ControlExpression,
      Crystal::Call,
    }

    def initialize(node)
      node.accept(self)
    end

    def visit(node : Crystal::ASTNode)
      true
    end

    {% for node in NODES %}
      {% getter_name = node.stringify.split("::").last.underscore + "_nodes" %}

      getter {{ getter_name.id }} = [] of {{ node }}

      def visit(node : {{ node }})
        {{ getter_name.id }} << node
        true
      end
    {% end %}
  end
end

def with_presenter(klass, *args, deansify = true, **kwargs, &)
  io = IO::Memory.new

  presenter = klass.new(io)
  presenter.run(*args, **kwargs)

  output = io.to_s
  output = Ameba::Formatter::Util.deansify(output).to_s if deansify

  yield presenter, output
end

def as_node(source, *, wants_doc = false)
  Crystal::Parser.new(source)
    .tap(&.wants_doc = wants_doc)
    .parse
end

def as_nodes(source, *, wants_doc = false)
  Ameba::TestNodeVisitor.new(as_node(source, wants_doc: wants_doc))
end

# Yields the scope of the `foo` call within the *source*, as constructed
# by the `ScopedNodeVisitor` up to that call, together with the call itself.
def at_foo_call(source, &block : Ameba::AST::Scope, Crystal::Call -> T) forall T
  result = nil
  Ameba::AST::ScopedNodeVisitor.new(as_node(source)) do |node, scope|
    if node.is_a?(Crystal::Call) && node.name == "foo"
      result = block.call(scope, node)
    end
  end
  result.should_not be_nil
end

# Yields paths to temporary source files, deleting whatever got created there.
def with_temp_files(count, &)
  paths = Array.new(count) { File.tempname("source", ".cr") }
  yield paths
ensure
  paths.try(&.each { |path| File.delete(path) rescue nil })
end

# :ditto:
def with_temp_file(&)
  with_temp_files(1) { |paths| yield paths.first }
end

def trailing_whitespace
  ' '
end

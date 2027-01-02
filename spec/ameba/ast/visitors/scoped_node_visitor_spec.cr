require "../../../spec_helper"

private def values_at_foo(source, name = "a")
  at_foo_call(source, &.find_variable(name).try(&.assignments.map(&.value.to_s)))
end

private def enclosing_at_foo(source)
  at_foo_call(source, &.enclosing_nodes.map(&.class.name.split("::").last))
end

private def yielded_calls(source)
  calls = [] of String
  Ameba::AST::ScopedNodeVisitor.new(as_node(source)) do |node, _|
    calls << node.name if node.is_a?(Crystal::Call)
  end
  calls
end

module Ameba::AST
  describe ScopedNodeVisitor do
    it "yields the nodes" do
      types = Set(String).new
      ScopedNodeVisitor.new(as_node(<<-'CRYSTAL')) { |node, _| types << node.class.name }
        def foo(a)
          b = "#{a}"
          b += "c" if a || a && a
          unless a
          end
          case a
          when 1
          end
          bar
        end
        CRYSTAL
      types.should eq {{ ScopedNodeVisitor::NODES.map { |type| "Crystal::#{type.id}" } }}.to_set
    end

    it "passes the nodes to the rule" do
      rule = ScopeRule.new
      ScopedNodeVisitor.new rule, Source.new <<-CRYSTAL
        foo
        3.times { bar }
        CRYSTAL
      rule.scopes.size.should eq 3
      rule.scopes.map(&.top_level?).should eq [true, true, false]
    end

    it "doesn't visit the macro code" do
      yielded_calls(<<-CRYSTAL).should eq %w[baz]
        macro foo
          {% bar(1) %}
          bar
        end

        a = {{ bar(1) }}

        {% if flag?(:foo) %}
          bar
        {% end %}

        {% for a in b %}
          bar
        {% end %}

        baz
        CRYSTAL
    end

    describe "scopes" do
      it "creates a scope for the def" do
        at_foo_call("a = 1\ndef bar(b)\n  foo\nend") do |scope, _|
          scope.def?.should be_true
          scope.find_variable("a").should be_nil
          scope.find_variable("b").should_not be_nil
        end
      end

      it "creates a scope for the block" do
        at_foo_call("a = 1\nbar { |b| foo }") do |scope, _|
          scope.block?.should be_true
          scope.outer_scope.should_not(be_nil).inner_scopes.should eq [scope]
          scope.find_variable("a").should_not be_nil
          scope.arguments.map(&.name).should eq %w[b]
        end
      end

      it "creates a scope for the proc" do
        at_foo_call("->(a : Int32) { foo }") do |scope, _|
          scope.block?.should be_true
          scope.arguments.map(&.name).should eq %w[a]
        end
      end

      it "doesn't create a scope for the type definition" do
        at_foo_call("class Bar\n  a = 1\n  foo\nend") do |scope, _|
          scope.top_level?.should be_true
          scope.find_variable("a").should_not be_nil
        end
      end

      it "yields the def within the outer scope" do
        ScopedNodeVisitor.new(as_node("def foo\nend")) do |node, scope|
          node.should be_a(Crystal::Def)
          scope.top_level?.should be_true
        end
      end
    end

    describe "variables" do
      it "knows only the assignments made so far" do
        values_at_foo("a = 1\nfoo\na = 2").should eq %w[1]
      end

      it "doesn't know the variables assigned later" do
        at_foo_call("foo\na = 1", &.find_variable("a").nil?).should be_true
      end

      it "doesn't know the variable within its own value" do
        at_foo_call("a = foo", &.find_variable("a").nil?).should be_true
      end

      it "records the nested assignments" do
        values_at_foo("a = b = 1\nfoo").should eq ["b = 1"]
        values_at_foo("a = b = 1\nfoo", "b").should eq %w[1]
      end

      it "assigns the variable of the outer scope" do
        values_at_foo("a = 1\nbar { a = 2 }\nfoo").should eq %w[1 2]
      end

      it "assigns the variable of an intermediate scope" do
        values_at_foo("bar do\n  a = 1\n  baz { a = 2 }\n  foo\nend").should eq %w[1 2]
      end

      it "doesn't assign the variable of the outer scope declared later" do
        values_at_foo("bar { a = 1 }\na = 2\nfoo").should eq %w[2]
      end

      it "keeps the variable assigned within a block local to it" do
        at_foo_call("bar { a = 1 }\nfoo", &.find_variable("a").nil?).should be_true
        values_at_foo("bar { a = 1 }\nbaz { a = 2\n  foo }").should eq %w[2]
      end

      it "remembers the scope of an assignment" do
        at_foo_call("a = 1\nbar { |b| a = b }\nfoo") do |scope, _|
          assignment = scope.find_variable("a").should_not(be_nil).assignments.last
          assignment.scope.find_variable("b").should_not be_nil
        end
      end

      it "doesn't record the assignments without a value" do
        values_at_foo("a : Int32\nfoo").should be_empty
        values_at_foo("a = uninitialized Int32\nfoo").should be_empty
        values_at_foo("bar(out a)\nfoo").should be_empty
        values_at_foo("begin\nrescue a\n  foo\nend").should be_empty
        values_at_foo("a, *b = 1, 2, 3\nfoo").should be_empty
      end

      it "doesn't declare the fields as variables" do
        at_foo_call("class Bar\n  getter a : Int32 = 1\n  foo\nend", &.find_variable("a").nil?)
          .should be_true
      end

      it "doesn't record the references" do
        at_foo_call("a = 1\nbar(a)\nfoo", &.find_variable("a").try(&.references.empty?))
          .should be_true
      end
    end

    describe "enclosing nodes" do
      it "lists the nodes around the yielded one, the outermost first" do
        enclosing_at_foo("if a\n  begin\n    foo\n  rescue\n  end\nend")
          .should eq %w[If ExceptionHandler]
        enclosing_at_foo("case a\nwhen 1\n  unless b\n    foo\n  end\nend")
          .should eq %w[Case When Unless]
      end

      it "doesn't include the yielded node" do
        enclosing_at_foo("foo").should be_empty
      end

      it "starts over within an inner scope" do
        enclosing_at_foo("if a\n  bar { foo }\nend").should be_empty
        enclosing_at_foo("if a\n  bar { b = foo }\nend").should eq %w[Assign]
      end

      it "includes the nodes of the inner scopes" do
        at_foo_call("if a\n  bar { b = foo }\nend") do |scope, _|
          scope.outer_scope.should_not(be_nil).enclosing_nodes.map(&.class.name.split("::").last)
        end.should eq %w[If Call Assign]
      end

      it "is empty once the scope is visited" do
        at_foo_call("if a\n  bar { foo }\nend", &.itself).enclosing_nodes.should be_empty
      end
    end
  end
end

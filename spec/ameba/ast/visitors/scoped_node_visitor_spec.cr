require "../../../spec_helper"

private def yielded_calls(code)
  calls = [] of String
  Ameba::AST::ScopedNodeVisitor.new(as_node(code)) do |call, _|
    calls << call.name
  end
  calls
end

# Returns the result of the block called with the scope of the `foo` call.
private def at_foo(code, &block : Ameba::AST::Scope -> T) : T forall T
  results = [] of T
  Ameba::AST::ScopedNodeVisitor.new(as_node(code)) do |call, scope|
    results << block.call(scope) if call.name == "foo"
  end
  results.first
end

private def values_at_foo(code, name = "a")
  at_foo(code) do |scope|
    scope.find_variable(name).try(&.assignments.map(&.value_node.to_s))
  end
end

module Ameba::AST
  describe ScopedNodeVisitor do
    it "yields the calls" do
      yielded_calls("foo.bar(baz, a: qux) { quux }")
        .should eq %w[bar foo baz qux quux]
    end

    it "passes the calls to the rule" do
      rule = ScopeRule.new
      ScopedNodeVisitor.new rule, Source.new <<-CRYSTAL
        foo
        3.times { bar }
        CRYSTAL

      rule.scopes.size.should eq 3
      rule.scopes.map(&.top_level?).should eq [true, true, false]
    end

    it "yields the calls within the assignment targets" do
      yielded_calls("foo.bar ||= baz").should eq %w[bar foo baz]
    end

    it "doesn't visit the macro code" do
      yielded_calls(<<-CRYSTAL).should eq %w[baz]
        macro foo(a = bar)
          {% bar(1) %}
          bar
        end

        a = {{ bar(1) }}

        {% if flag?(:foo) %}
          bar
        {% end %}

        {% for a in bar(1) %}
          bar
        {% end %}

        baz
        CRYSTAL
    end

    context "scopes" do
      it "creates a scope for the def" do
        scope = at_foo(<<-CRYSTAL, &.itself)
          a = 1

          def bar(b)
            foo
          end
          CRYSTAL

        scope.def?.should be_true
        scope.find_variable("a").should be_nil
        scope.arguments.map(&.name).should eq %w[b]
      end

      it "visits the default values of the arguments within the def" do
        scope = at_foo(<<-CRYSTAL, &.itself)
          def bar(a = foo)
          end
          CRYSTAL

        scope.def?.should be_true
      end

      it "creates a scope for the block" do
        scope = at_foo(<<-CRYSTAL, &.itself)
          a = 1
          bar { |b| foo }
          CRYSTAL

        scope.block?.should be_true
        scope.find_variable("a").should_not be_nil
        scope.arguments.map(&.name).should eq %w[b]

        outer_scope = scope.outer_scope.should_not be_nil
        outer_scope.inner_scopes.should eq [scope]
      end

      it "creates a single scope for the proc" do
        scope = at_foo(<<-CRYSTAL, &.itself)
          ->(a : Int32) { foo }
          CRYSTAL

        scope.node.should be_a(Crystal::ProcLiteral)
        scope.arguments.map(&.name).should eq %w[a]

        outer_scope = scope.outer_scope.should_not be_nil
        outer_scope.top_level?.should be_true
      end

      {% for type in %w[class module].map(&.id) %}
        it "creates a scope for the {{ type }} def" do
          scope = at_foo(<<-CRYSTAL, &.itself)
            a = 1

            {{ type }} Bar
              foo
            end
            CRYSTAL

          scope.type_definition?.should be_true
          scope.top_level?.should be_false
        end
      {% end %}
    end

    context "variables" do
      it "knows only the assignments made so far" do
        values_at_foo(<<-CRYSTAL).should eq %w[1]
          a = 1
          foo
          a = 2
          CRYSTAL
      end

      it "doesn't know the variable within its own value" do
        at_foo("a = foo", &.find_variable("a").nil?).should be_true
      end

      it "records all kinds of assignments" do
        at_foo(<<-CRYSTAL, &.find_variable("a").try(&.assignments.map(&.node.class)))
          a = 1
          a += 2
          a, b = 3, 4
          a : Int32 = 5
          a = uninitialized Int32
          foo
          CRYSTAL
          .should eq [
            Crystal::Assign,
            Crystal::OpAssign,
            Crystal::MultiAssign,
            Crystal::TypeDeclaration,
            Crystal::UninitializedVar,
          ]
      end

      it "records the nested assignments" do
        values_at_foo(<<-CRYSTAL, "b").should eq %w[1]
          a = b = 1
          foo
          CRYSTAL
      end

      it "declares the splat variables" do
        at_foo(<<-CRYSTAL, &.find_variable("b").nil?).should be_false
          a, *b = 1, 2, 3
          foo
          CRYSTAL
      end

      it "assigns the variable of the outer scope" do
        values_at_foo(<<-CRYSTAL).should eq %w[1 2]
          a = 1
          bar { a = 2 }
          foo
          CRYSTAL
      end

      it "keeps the variable assigned within a block local to it" do
        at_foo(<<-CRYSTAL, &.find_variable("a").nil?).should be_true
          bar { a = 1 }
          foo
          CRYSTAL
      end

      it "remembers the scope of an assignment" do
        scope = at_foo(<<-CRYSTAL, &.find_variable("a").try(&.assignments.last.scope))
          a = 1
          bar { |b| a = b }
          foo
          CRYSTAL

        scope.should_not(be_nil).block?.should be_true
      end

      it "doesn't record the references" do
        scope = at_foo(<<-CRYSTAL, &.itself)
          a = 1
          bar(a, pointerof(a), @b)
          foo
          CRYSTAL

        scope.references.should be_empty
        scope.ivariables.should be_empty
        scope.find_variable("a").should_not(be_nil).references.should be_empty
      end
    end
  end
end

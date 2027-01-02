require "../../../spec_helper"

private def values_at_foo(source, name = "a")
  at_foo_call(source, &.find_variable(name).try(&.assignments.map(&.value?.to_s)))
end

private def replaced_at_foo(source, name = "a")
  at_foo_call(source) do |scope, call|
    scope.find_variable(name).try(&.assignments.map(&.replaces?(call)))
  end
end

module Ameba::AST
  describe Assignment do
    node = Crystal::NilLiteral.new
    scope = Scope.new(as_node("foo = 1"))
    variable = Variable.new(Crystal::Var.new("foo"), scope)

    describe "#initialize" do
      it "creates a new assignment with node and var" do
        assignment = Assignment.new(node, variable, scope)
        assignment.node.should_not be_nil
      end
    end

    describe "#value?" do
      it "returns the value of an assignment" do
        values_at_foo("a = 1\nfoo").should eq %w[1]
      end

      it "returns the value of an operator assignment" do
        values_at_foo("a = 1\na += 2\na ||= 3\nfoo").should eq %w[1 2 3]
      end

      it "returns the value of a type declaration" do
        values_at_foo("a : Int32 = 1\nfoo").should eq %w[1]
      end

      it "returns the respective value of a multiple assignment" do
        values_at_foo("a, b = 1, 2\nfoo").should eq %w[1]
        values_at_foo("a, b = 1, 2\nfoo", "b").should eq %w[2]
      end

      it "returns the only value of a multiple assignment" do
        values_at_foo("a, b = bar\nfoo", "b").should eq %w[bar]
      end

      it "returns nil if the values can't be told apart" do
        multi_assign = as_node("foo, *bar = 1, 2, 3")
        Assignment.new(multi_assign, variable, scope).value?.should be_nil
      end

      it "returns nil if there is no value" do
        call = as_node("foo(out x)").as(Crystal::Call)
        Assignment.new(call.args.first, variable, scope).value?.should be_nil
        Assignment.new(as_node("foo : Int32"), variable, scope).value?.should be_nil
      end
    end

    describe "#value" do
      it "returns the value" do
        Assignment.new(as_node("foo = 1"), variable, scope).value.to_s.should eq "1"
      end

      it "raises if there is no value" do
        expect_raises(Exception, "Assignment has no value") do
          Assignment.new(as_node("foo : Int32"), variable, scope).value
        end
      end
    end

    describe "#replaces?" do
      it "is true for a later statement of the same list" do
        replaced_at_foo("a = 1\nfoo(a)").should eq [true]
      end

      it "is true for a node nested within a later statement" do
        replaced_at_foo("a = 1\nbar { baz(foo(a)) if bat }").should eq [true]
      end

      it "is true for a multiple assignment with a value for each target" do
        replaced_at_foo("a, b = 1, 2\nfoo(a)").should eq [true]
      end

      it "is false for a multiple assignment with a single value" do
        replaced_at_foo("a, b = bar\nfoo(a)").should eq [false]
      end

      it "is false for an assignment nested within an earlier statement" do
        replaced_at_foo("a = 1 if bar\nfoo(a)").should eq [false]
        replaced_at_foo("bar && (a = 1)\nfoo(a)").should eq [false]
      end

      it "is false for an operator assignment" do
        replaced_at_foo("a = 1\na += 2\nfoo(a)").should eq [true, false]
      end

      it "is false if the list of statements is not known" do
        Assignment.new(node, variable, scope).replaces?(node).should be_false
      end
    end

    describe "#target_node" do
      it "returns the variable of the out argument" do
        call = as_node("foo(out x)").as(Crystal::Call)
        out_node = call.args.first.as(Crystal::Out)

        assignment = Assignment.new(out_node, variable, scope)
        assignment.target_node.should be(out_node.exp)
      end
    end

    describe "delegation" do
      it "delegates locations" do
        assignment = Assignment.new(node, variable, scope)
        assignment.location.should eq node.location
        assignment.end_location.should eq node.end_location
      end

      it "delegates end location to the rescue node" do
        handler = as_node(<<-CRYSTAL).as(Crystal::ExceptionHandler)
          begin
          rescue ex
            puts ex
          end
          CRYSTAL
        rescues = handler.rescues.should_not be_nil

        assignment = Assignment.new(rescues.first, variable, scope)
        location = assignment.location.should_not be_nil
        end_location = assignment.end_location.should_not be_nil

        {location.line_number, location.column_number}.should eq({2, 1})
        {end_location.line_number, end_location.column_number}.should eq({2, 9})
      end

      it "delegates to_s" do
        assignment = Assignment.new(node, variable, scope)
        assignment.to_s.should eq node.to_s
      end

      it "delegates scope" do
        assignment = Assignment.new(node, variable, scope)
        assignment.scope.should eq variable.scope
      end
    end

    describe "#referenced_in_preceding_inner_scope?" do
      it "returns true if the variable is referenced in a preceding block" do
        rule = ScopeRule.new
        ScopeVisitor.new rule, Source.new <<-CRYSTAL
          def foo
            a = 1
            callback = -> { a }
            a = 2
          end
          CRYSTAL
        scope = rule.scopes.find!(&.def?)
        variable = scope.find_variable("a").should_not be_nil

        variable.assignments.map(&.referenced_in_preceding_inner_scope?)
          .should eq [false, true]
      end

      it "returns false if the variable is referenced in the same scope only" do
        rule = ScopeRule.new
        ScopeVisitor.new rule, Source.new <<-CRYSTAL
          def foo
            a = 1
            puts a
            a = 2
          end
          CRYSTAL
        scope = rule.scopes.find!(&.def?)
        variable = scope.find_variable("a").should_not be_nil

        variable.assignments.none?(&.referenced_in_preceding_inner_scope?)
          .should be_true
      end
    end

    describe "#address_taken_before?" do
      it "returns true only for the assignments following `pointerof`" do
        rule = ScopeRule.new
        ScopeVisitor.new rule, Source.new <<-CRYSTAL
          def foo
            a = 1
            ptr = pointerof(a)
            a = 2
          end
          CRYSTAL
        scope = rule.scopes.find!(&.def?)
        variable = scope.find_variable("a").should_not be_nil

        variable.assignments.map(&.address_taken_before?).should eq [false, true]
      end
    end
  end
end

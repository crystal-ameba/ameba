require "../../../spec_helper"

private def overwritten_at_foo?(source, name = "a")
  at_foo_call(source) do |scope, call|
    scope.find_variable(name).try(&.overwritten_before?(call))
  end
end

private def first_readable_at_foo(source, name = "a")
  at_foo_call(source) do |scope, call|
    scope.find_variable(name).try(&.first_readable(call))
  end
end

module Ameba::AST
  describe Variable do
    var_node = Crystal::Var.new("foo")
    scope = Scope.new(as_node("foo = 1"))

    describe "#initialize" do
      it "creates a new variable" do
        variable = Variable.new(var_node, scope)
        variable.node.should_not be_nil
      end
    end

    describe "delegation" do
      it "delegates locations" do
        variable = Variable.new(var_node, scope)
        variable.location.should eq var_node.location
        variable.end_location.should eq var_node.end_location
      end

      it "delegates name" do
        variable = Variable.new(var_node, scope)
        variable.name.should eq var_node.name
      end

      it "delegates to_s" do
        variable = Variable.new(var_node, scope)
        variable.to_s.should eq var_node.to_s
      end
    end

    describe "#special?" do
      it "returns truthy if it is a special `$?` var" do
        variable = Variable.new(Crystal::Var.new("$?"), scope)
        variable.special?.should be_truthy
      end

      it "returns falsey otherwise" do
        variable = Variable.new(Crystal::Var.new("a"), scope)
        variable.special?.should be_falsey
      end
    end

    describe "#assign" do
      assign_node = as_node("foo=1")

      it "assigns the variable (creates a new assignment)" do
        variable = Variable.new(var_node, scope)
        variable.assign(assign_node, scope)
        variable.assignments.empty?.should be_false
      end

      it "can create multiple assignments" do
        variable = Variable.new(var_node, scope)
        variable.assign(assign_node, scope)
        variable.assign(assign_node, scope)
        variable.assignments.size.should eq 2
      end
    end

    describe "#reference" do
      it "references the existed assignment" do
        variable = Variable.new(var_node, scope)
        variable.assign(as_node("foo=1"), scope)
        variable.reference(var_node, scope)
        variable.references.empty?.should be_false
      end

      it "adds a reference to the scope" do
        scope = Scope.new(as_node("foo = 1"))
        variable = Variable.new(var_node, scope)
        variable.assign(as_node("foo=1"), scope)
        variable.reference(var_node, scope)
        scope.references.size.should eq 1
        scope.references.first.node.to_s.should eq "foo"
      end
    end

    describe "#captured_by_block?" do
      it "returns truthy if the variable is captured by block" do
        nodes = as_nodes <<-CRYSTAL
          def method
            a = 2
            3.times { |i| a = a + i }
          end
          CRYSTAL

        first_var_node = nodes.var_nodes.first

        scope = Scope.new(nodes.def_nodes.first)
        scope.add_variable(first_var_node)
        scope.inner_scopes << Scope.new(nodes.block_nodes.first, scope)

        variable = Variable.new(first_var_node, scope)
        variable.reference(nodes.var_nodes.last, scope.inner_scopes.last)

        variable.captured_by_block?.should be_truthy
      end

      it "returns falsy if the variable is not captured by the block" do
        scope = Scope.new as_node <<-CRYSTAL
          def method
            a = 1
          end
          CRYSTAL

        scope.add_variable(Crystal::Var.new("a"))
        variable = scope.variables.first

        variable.captured_by_block?.should be_falsey
      end
    end

    describe "#target_of?" do
      it "returns true if the variable is a target of Crystal::Assign node" do
        assign_node = as_nodes("foo=1").assign_nodes.last
        variable = Variable.new(assign_node.target.as(Crystal::Var), scope)
        variable.target_of?(assign_node).should be_true
      end

      it "returns true if the variable is a target of Crystal::OpAssign node" do
        assign_node = as_nodes("foo=1;foo+=1").op_assign_nodes.last
        variable = Variable.new(assign_node.target.as(Crystal::Var), scope)
        variable.target_of?(assign_node).should be_true
      end

      it "returns true if the variable is a target of Crystal::MultiAssign node" do
        assign_node = as_nodes("a,b,c={1,2,3}").multi_assign_nodes.last
        assign_node.targets.size.should_not eq 0
        assign_node.targets.each do |target|
          variable = Variable.new(target.as(Crystal::Var), scope)
          variable.target_of?(assign_node).should be_true
        end
      end

      it "returns true if the variable is a splat target of Crystal::MultiAssign node" do
        assign_node = as_nodes("a, *b = 1, 2, 3").multi_assign_nodes.last
        splat = assign_node.targets.last.as(Crystal::Splat)
        variable = Variable.new(splat.exp.as(Crystal::Var), scope)
        variable.target_of?(assign_node).should be_true
      end

      it "returns false if the node is not assign" do
        variable = Variable.new(Crystal::Var.new("v"), scope)
        variable.target_of?(as_node("nil")).should be_false
      end

      it "returns false if the variable is not a target of the assign" do
        variable = Variable.new(Crystal::Var.new("foo"), scope)
        variable.target_of?(as_node("bar = 1")).should be_false
      end
    end

    describe "#ignored?" do
      it "is true if variable is ignored" do
        variable = Variable.new(Crystal::Var.new("_var"), scope)
        variable.ignored?.should be_true
      end

      it "is false if variable is not ignored" do
        variable = Variable.new(Crystal::Var.new("v_ar"), scope)
        variable.ignored?.should be_false
      end

      it "is true if variable is a black hole" do
        variable = Variable.new(Crystal::Var.new("_"), scope)
        variable.ignored?.should be_true
      end
    end

    describe "#overwritten_before?" do
      {
        "a method"             => "def bar(a)\n  a = 1\n  foo(a)\nend",
        "a method with rescue" => "def bar(a)\n  a = 1\n  foo(a)\nrescue\n  0\nend",
        "a branch"             => "def bar(a)\n  if b\n    a = 1\n    foo(a)\n  end\nend",
        "a rescue branch"      => "def bar(a)\n  b\nrescue\n  a = 1\n  foo(a)\nend",
        "a loop"               => "def bar(a)\n  while b\n    a = 1\n    foo(a)\n  end\nend",
        "a block"              => "def bar(a)\n  spawn do\n    a = 1\n    foo(a)\n  end\nend",
        "its own block"        => "bar do |a|\n  a = 1\n  foo(a)\nend",
      }.each do |place, code|
        it "is true for the later statements of #{place}" do
          overwritten_at_foo?(code).should be_true
        end
      end

      {
        "a branch"             => "def bar(a)\n  if b\n    c\n    a = 1\n  end\n  foo(a)\nend",
        "a suffix condition"   => "def bar(a)\n  a = 1 if b\n  foo(a)\nend",
        "a block"              => "def bar(a)\n  b do\n    c\n    a = 1\n  end\n  foo(a)\nend",
        "the other branch"     => "def bar(a)\n  if b\n    a = 1\n    c\n  else\n    foo(a)\n  end\nend",
        "the rescued body"     => "def bar(a)\n  begin\n    a = 1\n    b\n  rescue\n    foo(a)\n  end\nend",
        "the body with ensure" => "def bar(a)\n  a = 1\n  b\nensure\n  foo(a)\nend",
      }.each do |place, code|
        it "is false if assigned within #{place}" do
          overwritten_at_foo?(code).should be_false
        end
      end

      it "is false if not assigned" do
        overwritten_at_foo?("def bar(a)\n  foo(a)\nend").should be_false
      end
    end

    describe "#first_readable" do
      it "returns the index of the last assignment replacing the value" do
        first_readable_at_foo("a = 1\na = 2\na = 3 if bar\nfoo(a)").should eq 1
      end

      it "returns 0 if none of the assignments replaces the value" do
        first_readable_at_foo("a = 1 if bar\na = 2 if baz\nfoo(a)").should eq 0
      end

      it "takes the assignments made since the last time into account" do
        indexes = [] of Int32
        ScopedNodeVisitor.new(as_node("a = 1\n2.times do\n  foo(a)\n  a = 2\n  foo(a)\nend")) do |node, foo_scope|
          next unless node.is_a?(Crystal::Call) && node.name == "foo"

          variable = foo_scope.find_variable("a").should_not be_nil
          indexes << variable.first_readable(node.args.first)
        end
        indexes.should eq [0, 1]
      end
    end

    describe "#first_kept_by" do
      it "returns the index of the overwrite" do
        at_foo_call("a = 1\na = 2\nfoo(a)", &.find_variable("a").try(&.first_kept_by(1)))
          .should eq 1
      end

      it "returns the index of an earlier assignment made within a block" do
        at_foo_call("a = 1\nbar { a = 2 }\na = 3\nfoo(a)", &.find_variable("a").try(&.first_kept_by(2)))
          .should eq 1
      end
    end

    describe "#eql?" do
      var = Crystal::Var.new("foo").at(Crystal::Location.new(nil, 1, 2))
      variable = Variable.new(var, scope)

      it "is false if node is not a Crystal::Var" do
        variable.eql?(as_node("nil")).should be_false
      end

      it "is false if node name is different" do
        variable.eql?(Crystal::Var.new("bar")).should be_false
      end

      it "is false if node has a different location" do
        variable.eql?(Crystal::Var.new("foo")).should be_false
      end

      it "is true otherwise" do
        variable.eql?(variable.node).should be_true
      end
    end
  end
end

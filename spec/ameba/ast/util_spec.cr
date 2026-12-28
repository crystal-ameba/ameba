require "../../spec_helper"

module Ameba::AST
  struct Test
    include Util
  end

  describe Util do
    subject = Test.new

    describe "#literal?" do
      [
        Crystal::ArrayLiteral.new,
        Crystal::BoolLiteral.new(false),
        Crystal::CharLiteral.new('a'),
        Crystal::HashLiteral.new,
        Crystal::NamedTupleLiteral.new,
        Crystal::NilLiteral.new,
        Crystal::NumberLiteral.new(42),
        Crystal::RegexLiteral.new(Crystal::StringLiteral.new("")),
        Crystal::StringLiteral.new(""),
        Crystal::SymbolLiteral.new(""),
        Crystal::TupleLiteral.new([] of Crystal::ASTNode),
        Crystal::RangeLiteral.new(
          Crystal::NilLiteral.new,
          Crystal::NilLiteral.new,
          true),
      ].each do |literal|
        it "returns true if node is #{literal}" do
          subject.literal?(literal).should be_true
        end
      end

      it "returns false if node is not a literal" do
        subject.literal?(Crystal::Nop).should be_false
      end
    end

    describe "#static/dynamic_literal?" do
      [
        Crystal::ArrayLiteral.new,
        Crystal::ArrayLiteral.new([
          Crystal::StringLiteral.new("foo"),
        ] of Crystal::ASTNode),
        Crystal::BoolLiteral.new(false),
        Crystal::CharLiteral.new('a'),
        Crystal::HashLiteral.new,
        Crystal::NamedTupleLiteral.new,
        Crystal::NilLiteral.new,
        Crystal::NumberLiteral.new(42),
        Crystal::RegexLiteral.new(Crystal::StringLiteral.new("foo")),
        Crystal::RegexLiteral.new(Crystal::StringInterpolation.new([
          Crystal::StringLiteral.new("foo"),
        ] of Crystal::ASTNode)),
        Crystal::StringLiteral.new("foo"),
        Crystal::StringInterpolation.new([
          Crystal::StringLiteral.new("foo"),
        ] of Crystal::ASTNode),
        Crystal::SymbolLiteral.new("foo"),
        Crystal::TupleLiteral.new([] of Crystal::ASTNode),
        Crystal::TupleLiteral.new([
          Crystal::StringLiteral.new("foo"),
        ] of Crystal::ASTNode),
        Crystal::RangeLiteral.new(
          Crystal::NumberLiteral.new(0),
          Crystal::NumberLiteral.new(10),
          true),
      ].each do |literal|
        it "properly identifies static node #{literal}" do
          subject.static_literal?(literal).should be_true
          subject.dynamic_literal?(literal).should be_false
        end
      end

      [
        Crystal::StringInterpolation.new([Crystal::Path.new(%w[Foo])] of Crystal::ASTNode),
        Crystal::ArrayLiteral.new([Crystal::Path.new(%w[Foo])] of Crystal::ASTNode),
        Crystal::TupleLiteral.new([Crystal::Path.new(%w[Foo])] of Crystal::ASTNode),
        Crystal::RegexLiteral.new(Crystal::StringInterpolation.new([
          Crystal::StringLiteral.new("foo"),
          Crystal::Path.new(%w[Foo]),
        ] of Crystal::ASTNode)),
        Crystal::RangeLiteral.new(
          Crystal::Path.new(%w[Foo]),
          Crystal::NumberLiteral.new(10),
          true),
        Crystal::RangeLiteral.new(
          Crystal::NumberLiteral.new(10),
          Crystal::Path.new(%w[Foo]),
          true),
      ].each do |literal|
        it "properly identifies dynamic node #{literal}" do
          subject.dynamic_literal?(literal).should be_true
          subject.static_literal?(literal).should be_false
        end
      end
    end

    describe "#assigned_var" do
      it "returns the assigned variable" do
        node = as_node("a, *b, @c, _ = 1, 2, 3, 4").as(Crystal::MultiAssign)
        a, b, c, underscore = node.targets

        subject.assigned_var(a).try(&.name).should eq "a"
        subject.assigned_var(b).try(&.name).should eq "b"
        subject.assigned_var(c).should be_nil
        subject.assigned_var(underscore).should be_nil
      end
    end

    describe "#path_name" do
      it "returns path name of the node" do
        path = Crystal::Path.new(%w[Foo Bar])
        subject.path_name(path).should eq "Foo::Bar"
      end

      it "returns global path name of the node including global prefix by default" do
        path = Crystal::Path.new(%w[Foo Bar], global: true)
        subject.path_name(path).should eq "::Foo::Bar"
      end

      it "returns global path name of the node including global prefix when requested" do
        path = Crystal::Path.new(%w[Foo Bar], global: true)

        subject.path_name(path, include_global: true).should eq "::Foo::Bar"
        subject.path_name(path, include_global: false).should eq "Foo::Bar"
      end

      it "returns `nil` for non-path nodes" do
        subject.path_name(Crystal::Global.new("foo")).should be_nil
        subject.path_name(Crystal::Var.new("foo")).should be_nil
      end
    end

    describe "#node_source" do
      it "returns original source of the node" do
        s = <<-CRYSTAL
          a = 1
          CRYSTAL
        node = Crystal::Parser.new(s).parse
        source = subject.node_source(node, s.split("\n"))
        source.should eq "a = 1"
      end

      it "returns original source of multiline node" do
        s = <<-CRYSTAL
          if ()
            :ok
          end
          CRYSTAL
        node = Crystal::Parser.new(s).parse
        source = subject.node_source(node, s.split("\n"))
        source.should eq <<-CRYSTAL
          if ()
            :ok
          end
          CRYSTAL
      end

      it "does not report source of node which has incorrect location" do
        s = <<-CRYSTAL
          module MyModule
            macro conditional_error_for_inline_callbacks
              {%
                raise ""
              %}
            end

            macro before_save(x = nil)
            end
          end
          CRYSTAL
        node = as_nodes(s).nil_literal_nodes.first
        source = subject.node_source(node, s.split("\n"))
        source.should eq "nil"
      end
    end

    describe "#flow_command?" do
      it "returns true if this is return" do
        node = as_node("return 22")
        subject.flow_command?(node, false).should be_true
      end

      it "returns true if this is a break in a loop" do
        node = as_node("break")
        subject.flow_command?(node, true).should be_true
      end

      it "returns false if this is a break out of loop" do
        node = as_node("break")
        subject.flow_command?(node, false).should be_false
      end

      it "returns true if this is a next in a loop" do
        node = as_node("next")
        subject.flow_command?(node, true).should be_true
      end

      it "returns false if this is a next out of loop" do
        node = as_node("next")
        subject.flow_command?(node, false).should be_false
      end

      it "returns true if this is raise" do
        node = as_node("raise e")
        subject.flow_command?(node, false).should be_true
      end

      it "returns true if this is exit" do
        node = as_node("exit")
        subject.flow_command?(node, false).should be_true
      end

      it "returns true if this is abort" do
        node = as_node("abort")
        subject.flow_command?(node, false).should be_true
      end

      it "returns false otherwise" do
        node = as_node("foobar")
        subject.flow_command?(node, false).should be_false
      end
    end

    describe "#flow_expression?" do
      it "returns true if this is a flow command" do
        node = as_node("return")
        subject.flow_expression?(node, true).should be_true
      end

      it "returns true if this is if-else consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          if foo
            return :foo
          else
            return :bar
          end
          CRYSTAL
        subject.flow_expression?(node, false).should be_true
      end

      it "returns true if this is unless-else consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          unless foo
            return :foo
          else
            return :bar
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this is case consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          case
          when 1
            return 1
          when 2
            return 2
          else
            return 3
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this is select consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          select
          when a = foo
            return 1
          when a = bar
            return 2
          else
            return 3
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this is exception handler consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          begin
            raise "exp"
          rescue ex
            return ex
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this while consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          while true
            return
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns false if this while with break" do
        node = as_node <<-CRYSTAL
          while true
            break
          end
          CRYSTAL
        subject.flow_expression?(node).should be_false
      end

      it "returns false if this while with break inside of a loop" do
        node = as_node <<-CRYSTAL
          while true
            break
          end
          CRYSTAL
        subject.flow_expression?(node, true).should be_false
      end

      it "returns true if this until consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          until false
            return
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns false if this until with break" do
        node = as_node <<-CRYSTAL
          until false
            break
          end
          CRYSTAL
        subject.flow_expression?(node).should be_false
      end

      it "returns false if this is a constant assignment" do
        node = as_node(%(FOO = abort "boom"))
        subject.flow_expression?(node).should be_false
      end

      it "returns false if this is an instance or class variable type declaration" do
        subject.flow_expression?(as_node(%(@foo : Int32 = raise "boom"))).should be_false
        subject.flow_expression?(as_node(%(@@foo : Int32 = raise "boom"))).should be_false
      end

      it "returns true if this is a local variable type declaration" do
        node = as_node(%(foo : Int32 = raise "boom"))
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this is an instance or class variable assignment" do
        subject.flow_expression?(as_node(%(@foo = raise "boom"))).should be_true
        subject.flow_expression?(as_node(%(@@foo = raise "boom"))).should be_true
      end

      it "returns false if this is an instance or class variable assignment in a type body" do
        subject.flow_expression?(as_node(%(@foo = raise "boom")), in_type_body: true).should be_false
        subject.flow_expression?(as_node(%(@@foo = raise "boom")), in_type_body: true).should be_false
      end

      it "returns true if this is a local variable assignment in a type body" do
        node = as_node(%(foo = raise "boom"))
        subject.flow_expression?(node, in_type_body: true).should be_true
      end

      it "returns false if this until with next inside of a loop" do
        node = as_node <<-CRYSTAL
          until something
            next
          end
          CRYSTAL
        subject.flow_expression?(node, true).should be_false
      end

      it "returns false if this while with a condition and a returning body" do
        node = as_node <<-CRYSTAL
          while something
            return
          end
          CRYSTAL
        subject.flow_expression?(node).should be_false
      end

      it "returns true if this infinite loop breaks only out of a nested block" do
        node = as_node <<-CRYSTAL
          loop do
            [1, 2].each { break }
          end
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns true if this expressions consumed by flow expressions" do
        node = as_node <<-CRYSTAL
          exp1
          exp2
          return
          CRYSTAL
        subject.flow_expression?(node).should be_true
      end

      it "returns false otherwise" do
        node = as_node <<-CRYSTAL
          exp1
          exp2
          CRYSTAL
        subject.flow_expression?(node).should be_false
      end
    end

    describe "#suffix?" do
      it "returns true if the node is a suffix `if`" do
        node = as_node("foo if bar")
        subject.suffix?(node).should be_true
      end

      it "returns true if the node is a suffix `if` (2)" do
        node = as_node("foo if bar.end")
        subject.suffix?(node).should be_true
      end

      it "returns true if the node is a suffix `unless`" do
        node = as_node("foo unless bar")
        subject.suffix?(node).should be_true
      end

      it "returns true if the node is a suffix `rescue`" do
        node = as_node("foo rescue bar")
        subject.suffix?(node).should be_true
      end

      it "returns true if the node is a suffix `ensure`" do
        node = as_node("foo ensure bar")
        subject.suffix?(node).should be_true
      end

      it "returns false if the node is not a suffix `if` or `unless`" do
        node = as_node("foo")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a ternary `if`" do
        node = as_node("foo ? bar : baz")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `if`" do
        node = as_node("if foo; bar; end")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `if` (2)" do
        node = as_node("if foo;bar;end")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `if` (3)" do
        node = as_node <<-CRYSTAL
          if foo
            bar
          end
          CRYSTAL
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `unless`" do
        node = as_node("unless foo; bar; end")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `rescue`" do
        node = as_node("begin; foo; rescue; end")
        subject.suffix?(node).should be_false
      end

      it "returns false if the node is a non-suffix `ensure`" do
        node = as_node("begin; foo; ensure; end")
        subject.suffix?(node).should be_false
      end
    end

    describe "#has_short_block?" do
      it "returns true if the node has a short block variant" do
        source = Source.new("foo :bar, &.baz")
        node = as_node(source.code)
        subject.has_short_block?(node, source.lines).should be_true
      end

      it "returns false if the node has a one line block" do
        source = Source.new("foo :bar { |x| x.baz? }")
        node = as_node(source.code)
        subject.has_short_block?(node, source.lines).should be_false
      end

      it "returns false if the node does not have a short block variant" do
        source = Source.new("foo :bar { |x| x.baz? }")
        node = as_node(source.code)
        subject.has_short_block?(node, source.lines).should be_false
      end

      it "returns false if the node does not have a block" do
        source = Source.new("foo :bar")
        node = as_node(source.code)
        subject.has_short_block?(node, source.lines).should be_false
      end
    end

    describe "#has_block?" do
      it "returns true if the node has a block" do
        node = as_node("%w[foo bar].first { :baz }")
        subject.has_block?(node).should be_true
      end

      it "returns true if the node has a block (shorthand)" do
        node = as_node("%w[foo bar].find(&.empty?)")
        subject.has_block?(node).should be_true
      end

      it "returns true if the node has a block (block argument)" do
        node = as_node("%w[foo bar].find(&block)")
        subject.has_block?(node).should be_true
      end

      it "returns true if the node has a block (forwarded block argument)" do
        node = as_node("%w[foo bar].find(&->foo)")
        subject.has_block?(node).should be_true
      end

      it "returns false if the node does not have a block" do
        node = as_node("%w[foo bar].first")
        subject.has_block?(node).should be_false
      end
    end

    describe "#has_arguments?" do
      it "returns false if the node has no arguments" do
        node = as_node("foo.bar")
        subject.has_arguments?(node).should be_false
      end

      it "returns true if the node has positional arguments" do
        node = as_node("foo.bar(1)")
        subject.has_arguments?(node).should be_true
      end

      it "returns true if the node has named arguments" do
        node = as_node("foo.bar(baz: 1)")
        subject.has_arguments?(node).should be_true
      end

      it "returns true if the node has splat arguments" do
        node = as_node("foo.bar(*baz)")
        subject.has_arguments?(node).should be_true
      end

      it "returns true if the node has double splat arguments" do
        node = as_node("foo.bar(**baz)")
        subject.has_arguments?(node).should be_true
      end
    end

    describe "#all_block_args" do
      it "returns an empty array if the block has no arguments" do
        node = as_node("foo { }").as(Crystal::Call)
        block = node.block.should be_a(Crystal::Block)

        subject.all_block_args(block).should be_empty
      end

      it "returns regular arguments" do
        node = as_node("foo { |bar, *baz| }").as(Crystal::Call)
        block = node.block.should be_a(Crystal::Block)

        subject.all_block_args(block).map(&.name).should eq %w[bar baz]
      end

      it "returns regular and unpacked arguments in order" do
        node = as_node("foo { |(a, (b, *c)), d, (e)| }").as(Crystal::Call)
        block = node.block.should be_a(Crystal::Block)

        subject.all_block_args(block).map(&.name).should eq %w[a b c d e]
      end
    end

    describe "#single_block_arg" do
      it "returns the only block argument" do
        node = as_node("foo { |bar| }").as(Crystal::Call)
        block = node.block.should be_a(Crystal::Block)

        arg = subject.single_block_arg(block).should_not be_nil
        arg.should be(block.args.first)
      end

      {
        "foo { }",
        "foo { |bar, baz| }",
        "foo { |*bar| }",
        "foo { |(bar)| }",
        "foo { |(bar, baz)| }",
      }.each do |code|
        it "returns nil for `#{code}`" do
          node = as_node(code).as(Crystal::Call)
          block = node.block.should be_a(Crystal::Block)

          subject.single_block_arg(block).should be_nil
        end
      end
    end

    describe "#takes_arguments?" do
      it "returns false if the node takes no arguments" do
        node = as_node("def foo; end")
        subject.takes_arguments?(node).should be_false
      end

      it "returns true if the node takes positional arguments" do
        node = as_node("def foo(bar); end")
        subject.takes_arguments?(node).should be_true
      end

      it "returns true if the node takes named arguments" do
        node = as_node("def foo(*, bar); end")
        subject.takes_arguments?(node).should be_true
      end

      it "returns true if the node has splat index" do
        node = as_node("def foo(*args); end")
        subject.takes_arguments?(node).should be_true
      end

      it "returns true if the node has double splat" do
        node = as_node("def foo(**kwargs); end")
        subject.takes_arguments?(node).should be_true
      end
    end

    describe "#raise?" do
      it "returns true if this is a raise method call" do
        node = as_node("raise e")
        subject.raise?(node).should be_true
      end

      it "returns true if this is a raise method call with multiple arguments" do
        node = as_node("raise \"message\", location")
        subject.raise?(node).should be_true
      end

      it "returns true if this is a raise method call with named arguments" do
        node = as_node(%(raise(message: "boom")))
        subject.raise?(node).should be_true
      end

      it "returns false if it has a receiver" do
        node = as_node("obj.raise e")
        subject.raise?(node).should be_false
      end

      it "returns false if there are no arguments" do
        node = as_node("raise")
        subject.raise?(node).should be_false
      end
    end

    describe "#exit?" do
      it "returns true if this is a exit method call" do
        node = as_node("exit")
        subject.exit?(node).should be_true
      end

      it "returns true if this is a exit method call with one argument" do
        node = as_node("exit 1")
        subject.exit?(node).should be_true
      end

      it "returns true if this is a Process.exit method call" do
        node = as_node("Process.exit 1")
        subject.exit?(node).should be_true

        node = as_node("::Process.exit")
        subject.exit?(node).should be_true
      end

      it "returns false if it has a receiver" do
        node = as_node("obj.exit")
        subject.exit?(node).should be_false

        node = as_node("Foo::Process.exit")
        subject.exit?(node).should be_false
      end

      it "returns false if size of the arguments doesn't match" do
        node = as_node("exit 1, 1")
        subject.exit?(node).should be_false
      end
    end

    describe "#abort?" do
      it "returns true if this is an abort method call" do
        node = as_node("abort")
        subject.abort?(node).should be_true
      end

      it "returns true if this is an abort method call with one argument" do
        node = as_node("abort \"message\"")
        subject.abort?(node).should be_true
      end

      it "returns true if this is an abort method call with two arguments" do
        node = as_node("abort \"message\", 1")
        subject.abort?(node).should be_true
      end

      it "returns false if it has a receiver" do
        node = as_node("obj.abort")
        subject.abort?(node).should be_false
      end

      it "returns false if size of the arguments doesn't match" do
        node = as_node("abort 1, 1, 1")
        subject.abort?(node).should be_false
      end
    end

    describe "#exhaustive_branches?" do
      it "returns true if this is a select" do
        node = as_node("select\nwhen x = ch.receive\nend").as(Crystal::Select)
        subject.exhaustive_branches?(node).should be_true
      end

      it "returns true if this is an exhaustive case" do
        node = as_node("case x\nin Int32\nend").as(Crystal::Case)
        subject.exhaustive_branches?(node).should be_true
      end

      it "returns false if this is a non-exhaustive case" do
        node = as_node("case x\nwhen Int32\nend").as(Crystal::Case)
        subject.exhaustive_branches?(node).should be_false
      end
    end

    describe "#endless_loop_condition?" do
      it "returns true if this is a while true / until false loop" do
        subject.endless_loop_condition?(as_node("while true; break; end")).should be_true
        subject.endless_loop_condition?(as_node("until false; break; end")).should be_true
      end

      it "returns false if this is a loop with a condition" do
        subject.endless_loop_condition?(as_node("while foo; end")).should be_false
        subject.endless_loop_condition?(as_node("until true; end")).should be_false
        subject.endless_loop_condition?(as_node("loop { }")).should be_false
      end
    end

    describe "#endless_loop?" do
      it "returns true if this is a loop without break" do
        subject.endless_loop?(as_node("while true; next; end")).should be_true
        subject.endless_loop?(as_node("until false; foo; end")).should be_true
        subject.endless_loop?(as_node("loop { [1].each { break } }")).should be_true
      end

      it "returns false if this is a loop with break" do
        subject.endless_loop?(as_node("while true; break if foo; end")).should be_false
        subject.endless_loop?(as_node("loop { break }")).should be_false
      end

      it "returns false if this is a loop with a condition" do
        subject.endless_loop?(as_node("while foo; return; end")).should be_false
      end

      it "returns false if this is not a loop" do
        subject.endless_loop?(as_node("foo { }")).should be_false
        subject.endless_loop?(as_node("loop(&block)")).should be_false
      end
    end

    describe "#loop?" do
      it "returns true if this is a loop method call with a block" do
        node = as_node("loop { }")
        subject.loop?(node).should be_true
      end

      it "returns true if this is a loop method call with a block arg" do
        node = as_node("loop(&block)")
        subject.loop?(node).should be_true
      end

      it "returns false if there is no block" do
        node = as_node("loop")
        subject.loop?(node).should be_false
      end

      it "returns false if it has a receiver" do
        node = as_node("obj.loop")
        subject.loop?(node).should be_false
      end

      it "returns false if size of the arguments doesn't match" do
        node = as_node("loop 1")
        subject.loop?(node).should be_false
      end
    end

    describe "#operator_method_name?" do
      it "returns true for operator method names" do
        %w[+ - * / == != ~= !~ <=>].each do |op|
          subject.operator_method_name?(op).should be_true
        end
      end

      it "returns false for non-operator method names" do
        %w[foo? foo! ->].each do |op|
          subject.operator_method_name?(op).should be_false
        end
      end
    end

    describe "#operator_method?" do
      it "returns true for operator method definitions" do
        node = as_node("def +(other); end")
        subject.operator_method?(node).should be_true
      end

      it "returns false for other method definitions" do
        node = as_node("def method; end")
        subject.operator_method?(node).should be_false
      end

      it "returns true for operator method calls" do
        node = as_node("obj + 1")
        subject.operator_method?(node).should be_true
      end

      it "returns false for other method calls" do
        node = as_node("obj.method")
        subject.operator_method?(node).should be_false
      end

      it "returns false for procs" do
        node = as_node("-> { nil }")
        subject.operator_method?(node).should be_false
      end
    end

    describe "#setter_method_name?" do
      it "returns true for setter method names" do
        %w[__foo= foo= []=].each do |op|
          subject.setter_method_name?(op).should be_true
        end
      end

      it "returns false for operator method names" do
        %w[== !=].each do |op|
          subject.setter_method_name?(op).should be_false
        end
      end

      it "returns false for non-operator method names" do
        %w[foo foo? foo!].each do |op|
          subject.setter_method_name?(op).should be_false
        end
      end
    end

    describe "#setter_method?" do
      it "returns true for setter method definitions" do
        node = as_node("def foo=(@foo); end")
        subject.setter_method?(node).should be_true
      end

      it "returns false for other method definitions" do
        node = as_node("def foo; end")
        subject.setter_method?(node).should be_false
      end

      it "returns true for setter method calls" do
        node = as_node("foo.bar = 123")
        subject.setter_method?(node).should be_true
      end

      it "returns false for regular method calls" do
        node = as_node("obj.method")
        subject.setter_method?(node).should be_false
      end

      it "returns false for procs" do
        node = as_node("-> { nil }")
        subject.setter_method?(node).should be_false
      end
    end

    describe "#nodoc?" do
      it "returns true if a node has a single `:nodoc:` annotation" do
        node = as_node <<-CRYSTAL, wants_doc: true
          # :nodoc:
          def foo; end
          CRYSTAL

        subject.nodoc?(node).should be_true
      end

      it "returns true if a node has a `:nodoc:` annotation in the first line" do
        node = as_node <<-CRYSTAL, wants_doc: true
          # :nodoc:
          #
          # foo
          def foo; end
          CRYSTAL

        subject.nodoc?(node).should be_true
      end

      it "returns false if a node has a `:nodoc:` annotation in the middle" do
        node = as_node <<-CRYSTAL, wants_doc: true
          # foo
          # :nodoc:
          # bar
          def foo; end
          CRYSTAL

        subject.nodoc?(node).should be_false
      end
    end

    describe "#heredoc?" do
      it "returns true if a Crystal::NamedArgument node is a heredoc string" do
        source = Source.new <<-CRYSTAL
          foo(bar: <<-FOO)
            baz
            FOO
          CRYSTAL

        node = source.ast
          .should be_a(Crystal::Call)

        named_arg = node.named_args.try(&.last?)
          .should_not be_nil

        subject.heredoc?(named_arg, source)
          .should be_true
      end

      it "returns true if a node is a heredoc string" do
        source = Source.new <<-CRYSTAL
          <<-FOO
            This is a heredoc
            FOO
          CRYSTAL

        subject.heredoc?(source.ast, source).should be_true
      end

      it "returns true if a node is a heredoc string interpolation" do
        source = Source.new <<-'CRYSTAL'
          <<-FOO
            This is a heredoc #{1 + 2}
            FOO
          CRYSTAL

        subject.heredoc?(source.ast, source).should be_true
      end

      it "returns false if a node is a regular string interpolation" do
        source = Source.new <<-'CRYSTAL'
          "This is not a heredoc #{1 + 2}"
          CRYSTAL

        subject.heredoc?(source.ast, source).should be_false
      end
    end

    describe "#balanced_parentheses?" do
      it "returns true if the parentheses match" do
        code = "foo(1)"
        subject.balanced_parentheses?(as_node(code), [code]).should be_true
      end

      it "returns false if the closing one is left out of the node" do
        code = "[] of (Foo ->)"
        subject.balanced_parentheses?(as_node(code), [code]).should be_false
      end
    end

    describe "#control_exp_code" do
      it "returns the exp code of a control expression" do
        s = "return 1"
        node = as_node(s).as Crystal::ControlExpression
        exp_code = subject.control_exp_code(node, [s])
        exp_code.should eq "1"
      end

      it "wraps implicit tuple literal with curly brackets" do
        s = "return 1, 2"
        node = as_node(s).as Crystal::ControlExpression
        exp_code = subject.control_exp_code(node, [s])
        exp_code.should eq "{1, 2}"
      end

      {
        "return(1)"             => "1",
        "return( 1 )"           => "1",
        "return(1,)"            => "1",
        "next(1)"               => "1",
        "return(nil)"           => "nil",
        "return(a)"             => "a",
        "return(@a)"            => "@a",
        "return(:a)"            => ":a",
        %(return("a"))          => %("a"),
        "return(A::B)"          => "A::B",
        "return([1, 2])"        => "[1, 2]",
        "return({1, 2})"        => "{1, 2}",
        "return(a.b)"           => "a.b",
        "return(a.b?)"          => "a.b?",
        "return(foo(1))"        => "foo(1)",
        "return(a.b(1, 2))"     => "a.b(1, 2)",
        "return((1))"           => "(1)",
        "return(1, 2)"          => "{1, 2}",
        "return(1, 2,)"         => "{1, 2}",
        "return(\n  1\n)"       => "1",
        "return(1 + 2)"         => "1 + 2",
        "return(a > 0)"         => "a > 0",
        "return(a | b)"         => "a | b",
        "return(a ? 1 : 2)"     => "(a ? 1 : 2)",
        "return(a = 1)"         => "(a = 1)",
        "return(a || b)"        => "(a || b)",
        "return(!a)"            => "(!a)",
        "return(foo 1)"         => "(foo 1)",
        "return(a.b 1)"         => "(a.b 1)",
        "return(a.+ 1, 2)"      => "(a.+ 1, 2)",
        "return(a <=> b { 1 })" => "a <=> b { 1 }",
        "return(foo a: 1)"      => "(foo a: 1)",
        "return(a[1])"          => "(a[1])",
        "return(foo &block)"    => "(foo &block)",
        "return(foo { 1 })"     => "(foo { 1 })",
        "return(foo do end)"    => "(foo do end)",
        "return(foo(1) { 2 })"  => "(foo(1) { 2 })",
      }.each do |code, expected|
        it "returns `#{expected.inspect}` for `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_code(node, code.split('\n')).should eq expected
        end
      end

      [
        "return(1 # comment\n)",
        "return( # comment\n  1\n)",
        "return(1, # comment\n)",
        "return()",
        "return(<<-TEXT)\n  a\n  TEXT",
        "return(<<-TEXT\n  a\n  TEXT\n)",
        "return(\"a\" + <<-TEXT\n  a\n  TEXT\n)",
        "return(foo(<<-TEXT\n  a\n  TEXT\n))",
      ].each do |code|
        it "returns nil for `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_code(node, code.split('\n')).should be_nil
        end
      end

      it "returns the code of a tightly binding heredoc if it's an operand" do
        code = "return <<-TEXT\n  a\n  TEXT"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_code(node, code.split('\n'), operand: true).should eq "<<-TEXT\n  a\n  TEXT"
      end

      it "returns nil if a heredoc would have to be wrapped in parentheses" do
        code = "return foo <<-TEXT\n  a\n  TEXT"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_code(node, code.split('\n'), operand: true).should be_nil
      end

      it "wraps loosely binding code if it's an operand" do
        s = "return a ? 1 : 2"
        node = as_node(s).as Crystal::ControlExpression
        subject.control_exp_code(node, [s], operand: true).should eq "(a ? 1 : 2)"
        subject.control_exp_code(node, [s]).should eq "a ? 1 : 2"
      end

      it "doesn't wrap tightly binding code if it's an operand" do
        ["return a", "return 1", "return foo(1)", "return 1, 2", "return {1, 2}"].each do |code|
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_code(node, [code], operand: true)
            .should eq subject.control_exp_code(node, [code])
        end
      end

      it "doesn't wrap parenthesized code twice if it's an operand" do
        s = "return(a ? 1 : 2)"
        node = as_node(s).as Crystal::ControlExpression
        subject.control_exp_code(node, [s], operand: true).should eq "(a ? 1 : 2)"
      end

      {
        "return {1, 2}, 3"               => "{ {1, 2}, 3 }",
        "return({1, 2}, 3)"              => "{ {1, 2}, 3 }",
        "return {a: 1}, 2"               => "{ {a: 1}, 2 }",
        "return {1, 2}, {3, 4}"          => "{ {1, 2}, {3, 4} }",
        "return 1, {2, 3}"               => "{1, {2, 3}}",
        "return {1, 2}"                  => "{1, 2}",
        "return({1, 2})"                 => "{1, 2}",
        "return <<-TEXT, 1\n  a\n  TEXT" => "{<<-TEXT, 1}",
      }.each do |code, expected|
        it "tells implicit tuple literals from explicit ones in `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_code(node, code.split('\n')).should eq expected
        end
      end

      it "returns nil if a heredoc ending an implicit tuple literal would have to be wrapped" do
        code = "return 1, <<-TEXT\n  a\n  TEXT"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_code(node, code.split('\n')).should be_nil
      end

      it "keeps comments within the argument" do
        code = "return(1, # comment\n  2\n)"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_code(node, code.split('\n')).should eq "{1, # comment\n  2}"
      end

      it "doesn't mistake `#` within the argument for a comment" do
        code = %(return("#"))
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_code(node, [code]).should eq %("#")
      end

      it "returns the exp code of a call with arguments in parentheses" do
        s = "return foo(1)"
        node = as_node(s).as Crystal::ControlExpression
        subject.control_exp_code(node, [s]).should eq "foo(1)"
      end

      it "returns the parentheses of an expression following a space" do
        s = "return (1)"
        node = as_node(s).as Crystal::ControlExpression
        subject.control_exp_code(node, [s]).should eq "(1)"
      end

      it "accepts explicit tuple literal" do
        s = "return {1, 2}"
        node = as_node(s).as Crystal::ControlExpression
        exp_code = subject.control_exp_code(node, [s])
        exp_code.should eq "{1, 2}"
      end
    end

    describe "#control_exp_parenthesized?" do
      it "returns true if parentheses directly follow the keyword" do
        ["return(1)", "return()", "return(1, 2)", "next(1)", "break(1)", "return(\n1\n)"].each do |code|
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_parenthesized?(node, code.split('\n')).should be_true
        end
      end

      it "returns false otherwise" do
        ["return", "return 1", "return (1)", "return foo(1)", "return (1), 2"].each do |code|
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_parenthesized?(node, [code]).should be_false
        end
      end
    end

    describe "#control_exp_replaceable?" do
      {
        "return 1"                     => true,
        "return (1)"                   => true,
        "return 1, 2"                  => true,
        "return"                       => false,
        "return(1)"                    => true,
        "return( 1, )"                 => true,
        "return(\n  1\n)"              => true,
        "return(1, 2)"                 => true,
        "return(1 # comment\n)"        => false,
        "return( # comment\n  1)"      => false,
        "return(<<-TEXT)\n  a\n  TEXT" => false,
        "return()"                     => false,
      }.each do |code, expected|
        it "returns #{expected} for `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_replaceable?(node, code.split('\n')).should eq expected
        end
      end
    end

    describe "#control_exp_replaceable? with code following" do
      {
        "return(a) if b"    => true,
        "return(a)if b"     => false,
        "return(a)unless b" => false,
        "return(1)if b"     => false,
        "return(a)rescue b" => false,
      }.each do |code, expected|
        it "returns #{expected} for `#{code}`" do
          node = Crystal::Parser.new(code).parse
          node = node.then if node.is_a?(Crystal::If | Crystal::Unless)
          node = node.body if node.is_a?(Crystal::ExceptionHandler)

          subject.control_exp_replaceable?(node.as(Crystal::ControlExpression), [code]).should eq expected
        end
      end
    end

    describe "#control_exp_replacement" do
      {
        "return 1"          => {1, 8, "1"},
        "return(1)"         => {1, 9, "1"},
        "return( 1 + 2 )"   => {1, 15, "1 + 2"},
        "return(\n  1\n)"   => {3, 1, "1"},
        "return(a ? 1 : 2)" => {1, 17, "(a ? 1 : 2)"},
        "return 1, 2"       => {1, 11, "{1, 2}"},
        "next(1)"           => {1, 7, "1"},
      }.each do |code, (line, column, expected)|
        it "returns the range and the code for `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          replacement = subject.control_exp_replacement(node, code.split('\n')).should_not be_nil

          replacement[0].should eq node.location
          {replacement[1].line_number, replacement[1].column_number}.should eq({line, column})
          replacement[2].should eq expected
        end
      end

      it "wraps the code if it's an operand" do
        code = "return a ? 1 : 2"
        node = as_node(code).as Crystal::ControlExpression
        replacement = subject.control_exp_replacement(node, [code], operand: true).should_not be_nil

        replacement[2].should eq "(a ? 1 : 2)"
      end

      ["return", "return()", "return(1 # comment\n)", "return(<<-TEXT)\n  a\n  TEXT"].each do |code|
        it "returns nil for `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          subject.control_exp_replacement(node, code.split('\n')).should be_nil
        end
      end
    end

    describe "#control_exp_end_location" do
      {
        "return"               => {1, 6},
        "return 1"             => {1, 8},
        "return (1)"           => {1, 10},
        "return foo(1)"        => {1, 13},
        "return(1)"            => {1, 9},
        "return( 1 )"          => {1, 11},
        "return((1))"          => {1, 11},
        "return(foo(1))"       => {1, 14},
        "return(1, 2)"         => {1, 12},
        "return(1,)"           => {1, 10},
        "return(1 ,)"          => {1, 11},
        "return(1, # c\n)"     => {2, 1},
        "return(1, 2,)"        => {1, 13},
        "return(\")\")"        => {1, 11},
        "return(é)"            => {1, 9},
        "return()"             => {1, 8},
        "return( )"            => {1, 9},
        "return(\n)"           => {2, 1},
        "return(\n  1\n)"      => {3, 1},
        "return(1 # )\n  )"    => {2, 3},
        "return(1 # a\n# b\n)" => {3, 1},
        "next(1)"              => {1, 7},
        "break(1)"             => {1, 8},
      }.each do |code, (line, column)|
        it "returns the end location of `#{code.inspect}`" do
          node = as_node(code).as Crystal::ControlExpression
          location = subject.control_exp_end_location(node, code.split('\n')).should_not be_nil
          {location.line_number, location.column_number}.should eq({line, column})
        end
      end

      it "finds the closing parenthesis past blank lines and comments" do
        code = "return(1\n\n  # a\n\n  # )\n)"
        node = as_node(code).as Crystal::ControlExpression
        location = subject.control_exp_end_location(node, code.split('\n')).should_not be_nil
        {location.line_number, location.column_number}.should eq({6, 1})
      end

      it "stops looking at the first line which can't come before the closing parenthesis" do
        code = "return(<<-TEXT)\n  a\n  TEXT\nfoo)"
        node = as_node("return(<<-TEXT)\n  a\n  TEXT").as Crystal::ControlExpression
        subject.control_exp_end_location(node, code.split('\n')).should eq node.end_location
      end

      it "ignores what follows the closing parenthesis" do
        code = "return(1) # )"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_end_location(node, [code]).try(&.column_number).should eq 9
      end

      it "falls back to the end location of the node" do
        code = "return(<<-TEXT)\n  a\n  TEXT"
        node = as_node(code).as Crystal::ControlExpression
        subject.control_exp_end_location(node, code.split('\n')).should eq node.end_location
      end

      it "returns a location usable to get the whole source" do
        code = "return(\n  1\n)"
        lines = code.split('\n')
        node = as_node(code).as Crystal::ControlExpression
        location = node.location.should_not be_nil
        end_location = subject.control_exp_end_location(node, lines).should_not be_nil
        subject.source_between(location, end_location, lines).should eq code
      end
    end

    describe "#name_location_or" do
      it "adjusts location column number by a given value" do
        node = as_node("def foo; end").as Crystal::Def
        subject.name_location_or(node, adjust_location_column_number: 10).to_s
          .should eq "{:1:15, :1:17}"
      end

      it "works on method call" do
        node = as_node("def foo; end").as Crystal::Def
        subject.name_location_or(node).to_s.should eq "{:1:5, :1:7}"
      end

      it "works on class definition" do
        node = as_node("class Foo; end").as Crystal::ClassDef
        subject.name_location_or(node).to_s.should eq "{:1:7, :1:9}"
      end

      it "works on module definition" do
        node = as_node("module Foo; end").as Crystal::ModuleDef
        subject.name_location_or(node).to_s.should eq "{:1:8, :1:10}"
      end
    end

    describe "#name_end_location" do
      it "works on method call" do
        node = as_node("name(foo)").as Crystal::Call
        subject.name_end_location(node).to_s.should eq ":1:4"
      end

      it "works on method definition" do
        node = as_node("def name; end").as Crystal::Def
        subject.name_end_location(node).to_s.should eq ":1:8"
      end

      it "works on macro definition" do
        node = as_node("macro name; end").as Crystal::Macro
        subject.name_end_location(node).to_s.should eq ":1:10"
      end

      it "works on class definition" do
        node = as_node("class Name; end").as Crystal::ClassDef
        subject.name_end_location(node).to_s.should eq ":1:10"
      end

      it "works on module definition" do
        node = as_node("module Name; end").as Crystal::ModuleDef
        subject.name_end_location(node).to_s.should eq ":1:11"
      end

      it "works on annotation definition" do
        node = as_node("annotation Name; end").as Crystal::AnnotationDef
        subject.name_end_location(node).to_s.should eq ":1:15"
      end

      it "works on enum definition" do
        node = as_node("enum Name; end").as Crystal::EnumDef
        subject.name_end_location(node).to_s.should eq ":1:9"
      end

      it "works on alias definition" do
        node = as_node("alias Name = Foo").as Crystal::Alias
        subject.name_end_location(node).to_s.should eq ":1:10"
      end

      it "works on generic" do
        node = as_node("Name(Foo)").as Crystal::Generic
        subject.name_end_location(node).to_s.should eq ":1:4"
      end

      it "works on include" do
        node = as_node("include Name").as Crystal::Include
        subject.name_end_location(node).to_s.should eq ":1:12"
      end

      it "works on extend" do
        node = as_node("extend Name").as Crystal::Extend
        subject.name_end_location(node).to_s.should eq ":1:11"
      end

      it "works on variable type declaration" do
        node = as_node("name : Foo").as Crystal::TypeDeclaration
        subject.name_end_location(node).to_s.should eq ":1:4"
      end

      it "works on uninitialized variable" do
        node = as_node("name = uninitialized Foo").as Crystal::UninitializedVar
        subject.name_end_location(node).to_s.should eq ":1:4"
      end

      it "works on lib definition" do
        node = as_node("lib Name; end").as Crystal::LibDef
        subject.name_end_location(node).to_s.should eq ":1:8"
      end

      it "works on lib type definition" do
        node = as_node("lib Foo; type Name = Bar; end").as(Crystal::LibDef).body
        node.class.should eq Crystal::TypeDef
        subject.name_end_location(node).to_s.should eq ":1:18"
      end

      it "works on metaclass" do
        node = as_node("foo : Name.class").as(Crystal::TypeDeclaration).declared_type
        node.class.should eq Crystal::Metaclass
        subject.name_end_location(node).to_s.should eq ":1:10"
      end
    end

    describe "#negated_condition?" do
      [
        "!a",
        "a && !b",
        "a || !b",
        "a && (b || !c)",
        "(!a)",
      ].each do |code|
        it "returns true for #{code}" do
          subject.negated_condition?(as_node(code)).should be_true
        end
      end

      [
        "a",
        "a && b",
        "a != b",
      ].each do |code|
        it "returns false for #{code}" do
          subject.negated_condition?(as_node(code)).should be_false
        end
      end
    end
  end
end

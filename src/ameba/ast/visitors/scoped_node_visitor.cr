require "./scope_building"

module Ameba::AST
  # AST Visitor that traverses the source and yields the nodes together
  # with the scope they belong to, as constructed up to that node: it holds
  # the variables declared and the assignments made so far, along with
  # the nodes around the yielded one (see `Scope#enclosing_nodes`).
  #
  # ```
  # AST::ScopedNodeVisitor.new(source.ast) do |node, scope|
  #   # ...
  # end
  # ```
  #
  # Unlike the `ScopeVisitor`:
  #
  # - only the methods, blocks and procs introduce a scope
  # - only the assignments with a value are recorded (see `Assignment#value`),
  #   each with the list of statements it's one of (see `Assignment#replaces?`)
  # - the variable references are not recorded
  # - the macro code is not visited
  class ScopedNodeVisitor < Crystal::Visitor
    include ScopeBuilding

    # List of nodes to be yielded.
    NODES = {
      And,
      Assign,
      Call,
      Case,
      Def,
      If,
      OpAssign,
      Or,
      StringInterpolation,
      Unless,
    }

    # The nodes being visited, the outermost first
    @visited_nodes = [] of Crystal::ASTNode
    @statement_lists = {} of UInt64 => StatementList

    # Creates a new visitor, which passes the nodes of the *source*
    # to the `test(source, node, scope)` method of the *rule*.
    def self.new(rule : Rule::Base, source : Source)
      new(source.ast) do |node, scope|
        rule.test(source, node, scope)
      end
    end

    # Creates a new visitor, which yields the nodes within the given *node*.
    def initialize(node : Crystal::ASTNode, &@block : Crystal::ASTNode, Scope ->)
      @current_scope = Scope.new(node) # top level scope
      @current_scope.visited_nodes = @visited_nodes

      node.accept(self)
    end

    private def on_scope_enter(node)
      @current_scope = Scope.new(node, @current_scope)
      @current_scope.visited_nodes = @visited_nodes
    end

    private def on_scope_end(node)
      # go up if this is not a top level scope
      if outer_scope = @current_scope.outer_scope
        @current_scope.visited_nodes = nil
        @current_scope = outer_scope
      end
    end

    private def on_assign_end(target, node)
      return unless target.is_a?(Crystal::Var)

      variable = declare_variable(target)
      assignment =
        Assignment.new(node, variable, @current_scope, statement_list(node))

      variable.assignments << assignment if assignment.value?
    end

    # :nodoc:
    def visit_any(node)
      {% begin %}
        case node
        when {{ NODES.map { |name| "Crystal::#{name.id}".id }.splat }}
          @block.call(node, @current_scope)
        end
      {% end %}

      @visited_nodes << node
      true
    end

    # :nodoc:
    def end_visit_any(node)
      @visited_nodes.pop?
    end

    # :nodoc:
    #
    # NOTE: Defined here to skip the check done by the `ScopeBuilding` for
    #       each node, since the scopes are left as soon as they're visited.
    def end_visit(node : Crystal::ASTNode)
    end

    # :nodoc:
    def end_visit(node : Crystal::Assign | Crystal::OpAssign | Crystal::MultiAssign | Crystal::UninitializedVar | Crystal::TypeDeclaration)
      super
    end

    # :nodoc:
    def visit(node : Crystal::Macro | Crystal::MacroExpression | Crystal::MacroIf | Crystal::MacroFor)
      false
    end

    # :nodoc:
    def visit(node : Crystal::Def)
      visit_scope(node, node.body)
    end

    # :nodoc:
    def visit(node : Crystal::ProcLiteral)
      visit_scope(node, node.def.body)
    end

    # :nodoc:
    def visit(node : Crystal::Call)
      node.obj.try(&.accept(self))
      node.args.each do |arg|
        # declares a field (or an argument) rather than a local variable,
        # i.e. `getter foo : Int32 = 1`
        arg = arg.value if arg.is_a?(Crystal::TypeDeclaration)
        arg.try(&.accept(self))
      end
      node.named_args.try(&.each(&.accept(self)))
      node.block_arg.try(&.accept(self))
      node.block.try { |block| visit_scope(block, block.body) }
      false
    end

    # :nodoc:
    #
    # Only the value is visited: it can't read the variable it's being
    # assigned to, unless declared before, and the target is written to.
    def visit(node : Crystal::Assign | Crystal::OpAssign)
      node.value.accept(self)
      false
    end

    # :nodoc:
    def visit(node : Crystal::MultiAssign)
      node.values.each(&.accept(self))
      false
    end

    # :nodoc:
    def visit(node : Crystal::TypeDeclaration)
      if (var = node.var).is_a?(Crystal::Var)
        declare_variable(var)
      end

      node.value.try(&.accept(self))
      false
    end

    # :nodoc:
    def visit(node : Crystal::Rescue)
      if name = node.name
        declare_variable(Crystal::Var.new(name).at(node.name_location))
      end
      true
    end

    # :nodoc:
    def visit(node : Crystal::Out)
      if (var = node.exp).is_a?(Crystal::Var)
        declare_variable(var)
      end
      true
    end

    # :nodoc:
    #
    # Neither the references, nor the instance variables are recorded.
    def visit(node : Crystal::Var | Crystal::InstanceVar | Crystal::PointerOf | Crystal::UninitializedVar)
      true
    end

    private def visit_scope(node, body)
      on_scope_enter(node)
      body.accept(self)
      on_scope_end(node)
      false
    end

    private def declare_variable(node : Crystal::Var) : Variable
      @current_scope.find_variable(node.name) ||
        @current_scope.add_variable(node)
    end

    # Returns the list of statements the assignment *node* is one of - being
    # visited, it's the last one of the visited nodes.
    #
    # NOTE: `foo += 1` and `foo, bar = baz` (might) keep a part of the value
    #       the variable had, instead of replacing it.
    private def statement_list(node) : StatementList?
      case node
      when Crystal::Assign
      when Crystal::MultiAssign
        return unless node.values.size == node.targets.size
      else
        return
      end

      return unless list = @visited_nodes[-2]?.as?(Crystal::Expressions)

      @statement_lists[list.object_id] ||= StatementList.new(list)
    end
  end
end

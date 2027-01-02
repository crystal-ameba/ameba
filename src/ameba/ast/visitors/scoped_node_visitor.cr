require "./scope_building"

module Ameba::AST
  # AST Visitor that traverses the source and yields the calls together
  # with the scope they belong to, as constructed up to that call: it holds
  # only the variables declared and the assignments made before it.
  #
  # ```
  # AST::ScopedNodeVisitor.new(source.ast) do |call, scope|
  #   # ...
  # end
  # ```
  #
  # Unlike the `ScopeVisitor`, it doesn't record the variable references,
  # and doesn't visit the macro code.
  class ScopedNodeVisitor < Crystal::Visitor
    include ScopeBuilding

    # Creates a new visitor, which passes the calls within the *source*
    # to the `test(source, node, scope)` method of the *rule*.
    def self.new(rule : Rule::Base, source : Source)
      new(source.ast) do |call, scope|
        rule.test(source, call, scope)
      end
    end

    # Creates a new visitor, which yields the calls within the given *node*.
    def initialize(node : Crystal::ASTNode, &@block : Crystal::Call, Scope ->)
      @current_scope = Scope.new(node) # top level scope

      node.accept(self)
    end

    private def on_scope_enter(node)
      @current_scope = Scope.new(node, @current_scope)
    end

    private def on_scope_end(node)
      # go up if this is not a top level scope
      if outer_scope = @current_scope.outer_scope
        @current_scope = outer_scope
      end
    end

    private def on_assign_end(target, node)
      return unless var = Util.assigned_var(target)

      variable =
        @current_scope.find_variable(var.name) ||
          @current_scope.add_variable(var)

      variable.assign(node, @current_scope)
    end

    # :nodoc:
    def visit(node : Crystal::Call)
      @block.call(node, @current_scope)
      true
    end

    # :nodoc:
    def visit(node : Crystal::Def)
      node.name == "->" || visit_scope(node)
    end

    # :nodoc:
    def visit(node : Crystal::ProcLiteral | Crystal::Block | Crystal::ClassDef | Crystal::ModuleDef)
      visit_scope(node)
    end

    # :nodoc:
    def visit(node : Crystal::Macro | Crystal::MacroExpression | Crystal::MacroIf | Crystal::MacroFor)
      false
    end

    # :nodoc:
    #
    # NOTE: The variables get declared by their assignments (once the assigned
    #       value is visited), and their references are not recorded.
    def visit(node : Crystal::Var | Crystal::InstanceVar | Crystal::PointerOf)
      true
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

    private def visit_scope(node)
      on_scope_enter(node)
      node.accept_children(self)
      on_scope_end(node)
      false
    end
  end
end

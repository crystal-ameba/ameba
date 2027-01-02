require "./base"

module Ameba::Rule::Security
  # A rule that disallows turning off TLS certificate verification.
  #
  # A client that does not verify the certificate of the server it talks to
  # can be redirected to a different host without noticing.
  #
  # For example, this is considered invalid:
  #
  # ```
  # context = OpenSSL::SSL::Context::Client.new
  # context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
  # ```
  #
  # And has to be written as the following:
  #
  # ```
  # context = OpenSSL::SSL::Context::Client.new
  # context.ca_certificates = "/path/to/ca.pem"
  # ```
  #
  # Each issue has a confidence level, and only the ones at `MinConfidence`
  # or above are reported:
  #
  # - `high`: `verify_mode = OpenSSL::SSL::VerifyMode::NONE`,
  #   `OpenSSL::SSL::Context::Client.insecure`, or `Context::Client.from_hash`
  #   with `"verify_mode" => "none"`.
  # - `medium`: the same under a condition, after a guard clause, or within
  #   a method whose name matches `OptInNamePattern` (a case-insensitive regex).
  #   Also a value that is only one of the possible ones.
  # - `low`: such a value in one of the above circumstances.
  #
  # A context created without the verification is not reported if it's given
  # another `verify_mode` later on within the same method. The contexts known
  # to be the server ones are not reported either, since `NONE` is their default.
  #
  # YAML configuration example:
  #
  # ```
  # Security/TlsVerificationDisabled:
  #   Enabled: true
  #   MinConfidence: high
  #   OptInNamePattern: insecure|unsafe|unverified|(no|skip)_?verif
  # ```
  #
  # Reference: [CWE-295](https://cwe.mitre.org/data/definitions/295.html)
  class TlsVerificationDisabled < Base
    properties do
      since_version "1.8.0"
      description "Disallows turning off TLS certificate verification"
      min_confidence :high, as: Confidence
      opt_in_name_pattern "insecure|unsafe|unverified|(no|skip)_?verif"
    end

    MSG_UNCONDITIONAL = "TLS certificate verification is turned off; " \
                        "remove this or pin the expected certificate"
    MSG_CONDITIONAL = "TLS certificate verification can be turned off here; " \
                      "make sure this cannot happen in production"

    private VERIFY_NONE = {
      "OpenSSL::SSL::VerifyMode::NONE",
      "OpenSSL::SSL::VerifyMode::None",
      "LibSSL::VerifyMode::NONE",
      "LibSSL::VerifyMode::None",
    }
    private CLIENT_CONTEXT = "OpenSSL::SSL::Context::Client"
    private SERVER_CONTEXT = "OpenSSL::SSL::Context::Server"

    # Number of variables and constants followed to find a value.
    private MAX_DEPTH = 4

    # Tells whether a value is `NONE` for sure, or only in some cases.
    private enum Resolution
      Branch
      Direct
    end

    def test(source)
      AST::ScopedNodeVisitor.new(self, source)
    end

    def test(source, node : Crystal::Call, scope : AST::Scope)
      return unless resolution = disabling(source, node, scope)

      root = method_scope(scope).node
      return if server_context?(source, node, scope, root)

      enclosing = EnclosingNodesFinder.new(root, node).nodes
      return if verified_later?(source, node, scope, root, enclosing.last?)

      confidence = resolution.direct? ? Confidence::High : Confidence::Medium

      if conditional?(enclosing) || after_guard_clause?(root, node) || opt_in_method?(root)
        confidence = confidence.lower || return
      end
      return if confidence < min_confidence

      issue_for(node, confidence.high? ? MSG_UNCONDITIONAL : MSG_CONDITIONAL)
    end

    private def disabling(source, call, scope) : Resolution?
      case call.name
      when "verify_mode="
        call.args.first?.try { |arg| none_resolution(source, arg, scope) }
      when "insecure"
        Resolution::Direct if source.constants.named?(call.obj, CLIENT_CONTEXT)
      when "from_hash"
        Resolution::Direct if source.constants.named?(call.obj, CLIENT_CONTEXT) &&
                              hash_without_verification?(call.args.first?)
      end
    end

    private def hash_without_verification?(node) : Bool
      case node
      when Crystal::HashLiteral, Crystal::NamedTupleLiteral
        node.entries.any? do |entry|
          key, value = entry.key, entry.value
          key = key.value if key.is_a?(Crystal::StringLiteral)

          key == "verify_mode" &&
            value.is_a?(Crystal::StringLiteral) && value.value == "none"
        end
      else
        false
      end
    end

    private def none_resolution(source, node, scope, depth = 0) : Resolution?
      return if depth > MAX_DEPTH

      if node.is_a?(Crystal::Expressions)
        node = node.expressions.last? || return
      end

      return Resolution::Direct if node.is_a?(Crystal::SymbolLiteral) && node.value == "none"
      return Resolution::Direct if source.constants.named?(node, *VERIFY_NONE)

      case value = source.constants.resolve(node)
      when Crystal::Var
        variable_resolution(source, value, scope, depth)
      when Crystal::Path
        none_resolution(source, value, scope, depth + 1) unless value.same?(node)
      else
        none_branch = branches(value).try &.any? do |branch|
          none_resolution(source, branch, scope, depth + 1)
        end
        Resolution::Branch if none_branch
      end
    end

    private def variable_resolution(source, var, scope, depth) : Resolution?
      return unless variable = scope.find_variable(var.name)

      assignments = variable.assignments
      resolutions = assignments.compact_map do |assignment|
        next unless value = assignment.value_node

        none_resolution(source, value, assignment.scope, depth + 1)
      end

      # any of the assigned values might be the one in use
      return resolutions.min? if resolutions.size == assignments.size

      Resolution::Branch unless resolutions.empty?
    end

    # Returns the values the *node* evaluates to, if it's a conditional one.
    private def branches(node)
      case node
      when Crystal::If, Crystal::Unless
        {node.then, node.else}
      when Crystal::And, Crystal::Or
        {node.left, node.right}
      when Crystal::Case
        bodies = node.whens.map(&.body)
        bodies << node.else.as(Crystal::ASTNode) if node.else
        bodies
      end
    end

    private def server_context?(source, call, scope, root) : Bool
      (root.is_a?(Crystal::Def) && source.constants.named?(root.return_type, SERVER_CONTEXT)) ||
        server_receiver?(source, call.obj, scope, root)
    end

    private def server_receiver?(source, receiver, scope, root, depth = 0) : Bool
      return false if depth > MAX_DEPTH

      case receiver
      when Crystal::Call
        receiver.name.in?("new", "insecure", "from_hash") &&
          source.constants.named?(receiver.obj, SERVER_CONTEXT)
      when Crystal::Var
        server_variable?(source, receiver.name, scope, root, depth)
      else
        false
      end
    end

    private def server_variable?(source, name, scope, root, depth) : Bool
      if root.is_a?(Crystal::Def)
        parameter = root.args.find(&.name.== name)
        return true if parameter && source.constants.named?(parameter.restriction, SERVER_CONTEXT)
      end

      return false unless variable = scope.find_variable(name)

      variable.assignments.any? do |assignment|
        node = assignment.node

        if node.is_a?(Crystal::TypeDeclaration)
          next true if source.constants.named?(node.declared_type, SERVER_CONTEXT)
        end
        next false unless value = assignment.value_node

        server_receiver?(source, value, assignment.scope, root, depth + 1)
      end
    end

    # Setting another mode on the same context afterwards
    # turns the verification back on.
    private def verified_later?(source, call, scope, root, assign) : Bool
      return false unless assign.is_a?(Crystal::Assign)
      return false unless (context = assign.target).is_a?(Crystal::Var)
      return false unless location = call.location

      name = context.name

      finder = CallFinder.new(root) do |node|
        receiver = node.obj

        node.name == "verify_mode=" &&
          receiver.is_a?(Crystal::Var) && receiver.name == name &&
          !!node.location.try(&.> location) &&
          !!node.args.first?.try { |arg| !none_resolution(source, arg, scope) }
      end
      finder.found?
    end

    private def conditional?(enclosing) : Bool
      enclosing.any? do |node|
        node.is_a?(Crystal::If | Crystal::Unless | Crystal::Case | Crystal::And | Crystal::Or)
      end
    end

    # `return context if verify` before the call leaves the rest
    # of the method under a condition.
    private def after_guard_clause?(root, call) : Bool
      return false unless root.is_a?(Crystal::Def)
      return false unless limit = call.location

      body = root.body
      statements = body.is_a?(Crystal::Expressions) ? body.expressions : [body]

      statements.any? do |statement|
        next false unless location = statement.location

        location < limit && guard_clause?(statement)
      end
    end

    private def guard_clause?(node) : Bool
      node.is_a?(Crystal::If | Crystal::Unless) &&
        (returns?(node.then) || returns?(node.else))
    end

    private def returns?(node) : Bool
      node = node.expressions.last? if node.is_a?(Crystal::Expressions)
      node.is_a?(Crystal::Return)
    end

    private def opt_in_method?(root) : Bool
      root.is_a?(Crystal::Def) &&
        root.name.matches?(Regex.new(opt_in_name_pattern, :ignore_case))
    end

    # Returns the scope of the method the given *scope* is within,
    # or the top level one.
    private def method_scope(scope)
      while scope.inherited? && (outer_scope = scope.outer_scope)
        scope = outer_scope
      end
      scope
    end

    # Finds the nodes enclosing the target one, from the outermost one.
    private class EnclosingNodesFinder < Crystal::Visitor
      getter nodes = [] of Crystal::ASTNode

      @found = false

      def initialize(node : Crystal::ASTNode, @target : Crystal::ASTNode)
        node.accept(self)
      end

      def visit_any(node)
        return false if @found

        @found = node.same?(@target)
        @nodes << node unless @found
        !@found
      end

      def end_visit_any(node)
        @nodes.pop unless @found
      end

      def visit(node : Crystal::ASTNode)
        true
      end
    end

    # Finds a call within the given method (or the top level code),
    # leaving out the other methods defined there.
    private class CallFinder < Crystal::Visitor
      getter? found = false

      def initialize(node : Crystal::ASTNode, &@block : Crystal::Call -> Bool)
        node.accept_children(self)
      end

      def visit(node : Crystal::Call)
        @found ||= @block.call(node)
        !found?
      end

      def visit(node : Crystal::Def)
        false
      end

      def visit(node : Crystal::ASTNode)
        !found?
      end
    end
  end
end

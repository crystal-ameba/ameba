require "./base"

module Ameba::Rule::Security
  # A rule that disallows turning off TLS certificate verification.
  #
  # A client that does not verify the certificate of the server it talks to can
  # be redirected to a different host without noticing.
  #
  # - High: `verify_mode = OpenSSL::SSL::VerifyMode::NONE`,
  #   `OpenSSL::SSL::Context::Client.insecure` or `Context::Client.from_hash`
  #   with `"verify_mode" => "none"`.
  # - Medium: the same under a condition, after a guard clause or in a method
  #   whose name matches `OptInNamePattern`, and `NONE` passed to another
  #   method.
  #
  # `insecure` is not reported when the same context gets another `verify_mode`
  # in the same method. Server contexts are not reported, because `NONE` is
  # their default.
  #
  # For example, this is considered invalid:
  #
  # ```
  # context = OpenSSL::SSL::Context::Client.new
  # context.verify_mode = OpenSSL::SSL::VerifyMode::NONE
  # client = HTTP::Client.new(host, tls: OpenSSL::SSL::Context::Client.insecure)
  # ```
  #
  # And has to be written as the following:
  #
  # ```
  # context = OpenSSL::SSL::Context::Client.new
  # context.ca_certificates = "/path/to/ca.pem"
  # client = HTTP::Client.new(host, tls: context)
  # ```
  #
  # YAML configuration example:
  #
  # ```
  # Security/TlsVerificationDisabled:
  #   Enabled: true
  #   MinConfidence: High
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

    MSG_UNCONDITIONAL = "TLS certificate verification is turned off; remove this or pin the expected certificate"
    MSG_CONDITIONAL   = "TLS certificate verification can be turned off here; make sure this cannot happen in production"
    MSG_PASSED_ON     = "`VerifyMode::NONE` is passed on here, so TLS certificate verification may be turned off"

    VERIFY_MODE_SETTER = "verify_mode="
    VERIFY_NONE        = "OpenSSL::SSL::VerifyMode::NONE"
    CLIENT_CONTEXT     = "OpenSSL::SSL::Context::Client"
    SERVER_CONTEXT     = "OpenSSL::SSL::Context::Server"
    INSECURE_CALL      = "insecure"
    FROM_HASH          = "from_hash"
    VERIFY_MODE_KEY    = "verify_mode"
    NONE_VALUE         = "none"
    NEW                = "new"
    COMPARISONS        = %w[== != === in? includes?]
    MAX_DEPTH          = 4

    private enum Resolution
      Branch
      Direct
    end

    @[YAML::Field(ignore: true)]
    private getter opt_in_name_regex : Regex do
      Regex.new(opt_in_name_pattern, :ignore_case)
    end

    def test(source, node : Crystal::Call, scope : AST::Scope)
      return if server_context?(source, node, scope)
      return unless confidence = confidence_for(source, node, scope)
      return if confidence < min_confidence

      issue_for(node, message_for(confidence, node))
    end

    private def confidence_for(source, call, scope) : Confidence?
      return unless confidence = shape_confidence(source, call, scope)
      return if verified_later?(source, call, scope)

      conditional?(call, scope) || opt_in_method?(scope) ? confidence.lower : confidence
    end

    # `insecure` only leaves the mode unset, so a `verify_mode =` with
    # another mode on the same context turns the verification on.
    private def verified_later?(source, call, scope) : Bool
      return false unless call.name == INSECURE_CALL

      assign = scope.enclosing_nodes.last?
      return false unless assign.is_a?(Crystal::Assign) && assign.value.same?(call)
      return false unless (target = assign.target).is_a?(Crystal::Var)

      context = target.name
      finder = CallFinder.new do |node|
        verifying_setter?(source, node, context, scope)
      end
      method_scope(scope).node.accept(finder)
      finder.found?
    end

    private def verifying_setter?(source, call, context : String, scope) : Bool
      receiver = call.obj
      return false unless call.name == VERIFY_MODE_SETTER
      return false unless receiver.is_a?(Crystal::Var) && receiver.name == context

      call.args.size == 1 && none_resolution(source, call.args.first, scope).nil?
    end

    private def shape_confidence(source, call, scope) : Confidence?
      if resolution = disabling(source, call, scope)
        return resolution.direct? ? Confidence::High : Confidence::Medium
      end

      Confidence::Medium if passes_none?(source, call)
    end

    private def disabling(source, call, scope) : Resolution?
      if call.name == VERIFY_MODE_SETTER
        return unless call.obj && call.args.size == 1

        return none_resolution(source, call.args.first, scope)
      end

      Resolution::Direct if insecure_client?(source, call) || hash_without_verification?(source, call)
    end

    private def insecure_client?(source, call) : Bool
      call.name == INSECURE_CALL && source.constants.named?(call.obj, CLIENT_CONTEXT)
    end

    private def hash_without_verification?(source, call) : Bool
      return false unless call.name == FROM_HASH && source.constants.named?(call.obj, CLIENT_CONTEXT)

      case params = call.args.first?
      when Crystal::HashLiteral
        params.entries.any? { |entry| verification_off_entry?(entry.key, entry.value) }
      when Crystal::NamedTupleLiteral
        params.entries.any? { |entry| verification_off_entry?(entry.key, entry.value) }
      else
        false
      end
    end

    private def verification_off_entry?(key : Crystal::ASTNode | String, value : Crystal::ASTNode) : Bool
      name = key.is_a?(String) ? key : key.as?(Crystal::StringLiteral).try(&.value)
      text = value.as?(Crystal::StringLiteral).try(&.value)
      name == VERIFY_MODE_KEY && text == NONE_VALUE
    end

    private def none_resolution(source, node, scope, depth = 0) : Resolution?
      return if depth > MAX_DEPTH
      return Resolution::Direct if source.constants.named?(node, VERIFY_NONE)

      case value = source.constants.resolve(node)
      when Crystal::Var
        variable_resolution(source, value, scope, depth)
      when Crystal::If
        branch_resolution(source, value, scope, depth)
      when Crystal::Path
        none_resolution(source, value, scope, depth + 1) unless value.same?(node)
      end
    end

    private def variable_resolution(source, var, scope, depth) : Resolution?
      return unless variable = scope.find_variable(var.name)

      results = variable.assignments.compact_map do |assignment|
        none_resolution(source, assignment.value, assignment.scope, depth + 1)
      end
      results.includes?(Resolution::Direct) ? Resolution::Direct : results.first?
    end

    private def branch_resolution(source, node, scope, depth) : Resolution?
      arms = {node.then, node.else}
      Resolution::Branch if arms.any? { |arm| none_resolution(source, arm, scope, depth + 1) }
    end

    private def passes_none?(source, call) : Bool
      return false if call.name == VERIFY_MODE_SETTER || call.name.in?(COMPARISONS)

      call.args.any? { |arg| none_value?(source, arg) } ||
        !!call.named_args.try(&.any? { |arg| none_value?(source, arg.value) })
    end

    private def none_value?(source, node) : Bool
      case node
      when Crystal::HashLiteral
        node.entries.any? { |entry| none_value?(source, entry.value) }
      when Crystal::NamedTupleLiteral
        node.entries.any? { |entry| none_value?(source, entry.value) }
      else
        source.constants.named?(node, VERIFY_NONE)
      end
    end

    private def server_context?(source, call, scope) : Bool
      definition = method_scope(scope).node

      (definition.is_a?(Crystal::Def) && source.constants.named?(definition.return_type, SERVER_CONTEXT)) ||
        server_receiver?(source, call.obj, scope)
    end

    private def server_receiver?(source, receiver, scope, depth = 0) : Bool
      return false if depth > MAX_DEPTH

      case receiver
      when Crystal::Call
        receiver.name == NEW && source.constants.named?(receiver.obj, SERVER_CONTEXT)
      when Crystal::Var
        return false unless variable = scope.find_variable(receiver.name)

        variable.assignments.any? do |assignment|
          server_receiver?(source, assignment.value, assignment.scope, depth + 1)
        end
      else
        false
      end
    end

    private def conditional?(call, scope) : Bool
      method_scope(scope).enclosing_nodes.any? do |node|
        node.is_a?(Crystal::If | Crystal::Unless | Crystal::Case | Crystal::And | Crystal::Or)
      end || after_guard_clause?(call, scope)
    end

    # `return context if verify` before the call leaves the rest of the method under a condition.
    private def after_guard_clause?(call, scope) : Bool
      definition = method_scope(scope).node
      limit = call.location
      return false unless definition.is_a?(Crystal::Def) && limit

      body = definition.body
      statements = body.is_a?(Crystal::Expressions) ? body.expressions : [body]
      statements.any? do |statement|
        location = statement.location
        guard_clause?(statement) && !location.nil? && location < limit
      end
    end

    private def guard_clause?(node) : Bool
      node.is_a?(Crystal::If | Crystal::Unless) && (returns?(node.then) || returns?(node.else))
    end

    private def returns?(node) : Bool
      node = node.expressions.last? if node.is_a?(Crystal::Expressions)
      node.is_a?(Crystal::Return)
    end

    private def opt_in_method?(scope) : Bool
      definition = method_scope(scope).node
      definition.is_a?(Crystal::Def) && opt_in_name_regex.matches?(definition.name)
    end

    # Returns the scope of the method the given *scope* is within,
    # or the top level one.
    private def method_scope(scope : AST::Scope) : AST::Scope
      while scope.inherited? && (outer_scope = scope.outer_scope)
        scope = outer_scope
      end
      scope
    end

    private def message_for(confidence, call) : String
      return MSG_UNCONDITIONAL if confidence.high?

      call.name.in?(VERIFY_MODE_SETTER, INSECURE_CALL, FROM_HASH) ? MSG_CONDITIONAL : MSG_PASSED_ON
    end

    private class CallFinder < Crystal::Visitor
      getter? found = false

      def initialize(&@block : Crystal::Call -> Bool)
      end

      def visit(node : Crystal::Call)
        @found ||= @block.call(node)
        !found?
      end

      def visit(node : Crystal::ASTNode)
        !found?
      end
    end
  end
end

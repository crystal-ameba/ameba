require "../base"

module Ameba::Rule::Security
  # How sure a rule is that the reported code is an actual issue.
  enum Confidence
    Low
    Medium
    High

    # Returns the level right below this one, if any.
    def lower : Confidence?
      Confidence.from_value?(value - 1)
    end
  end

  # A general base class for security rules.
  #
  # The nodes are passed to the `test(source, node, scope)` method
  # together with the scope they belong to (see `AST::ScopedNodeVisitor`).
  abstract class Base < Ameba::Rule::Base
    def catch(source : Source)
      source.spec? ? source : super
    end

    def test(source)
      AST::ScopedNodeVisitor.new(self, source)
    end
  end
end

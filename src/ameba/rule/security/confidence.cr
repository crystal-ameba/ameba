module Ameba::Rule::Security
  # Tells how sure a rule is that the reported code is an actual issue.
  enum Confidence
    Low
    Medium
    High

    # Returns the level right below this one, if any.
    def lower : self?
      Confidence.from_value?(value - 1)
    end
  end
end

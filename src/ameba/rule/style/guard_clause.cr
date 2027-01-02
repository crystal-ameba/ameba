module Ameba::Rule::Style
  # Use a guard clause instead of wrapping the code inside a conditional
  # expression
  #
  # ```
  # # bad
  # def test
  #   if something
  #     work
  #   end
  # end
  #
  # # good
  # def test
  #   return unless something
  #
  #   work
  # end
  #
  # # also good
  # def test
  #   work if something
  # end
  #
  # # bad
  # if something
  #   raise "exception"
  # else
  #   ok
  # end
  #
  # # good
  # raise "exception" if something
  # ok
  #
  # # bad
  # if something
  #   foo || raise("exception")
  # else
  #   ok
  # end
  #
  # # good
  # foo || raise("exception") if something
  # ok
  # ```
  #
  # NOTE: Trailing conditionals without an `else` branch whose body is a single
  # `raise`, `return`, `exit`, or `abort` are accepted, since rewriting them
  # into a negated early `return` does not improve clarity.
  #
  # NOTE: Conditionals whose guard clause would produce an `unless` with a
  # compound negated condition such as `a && !b` are skipped to avoid
  # conflicting with `Style/NegatedConditionsInUnless`.
  #
  # YAML configuration example:
  #
  # ```
  # Style/GuardClause:
  #   Enabled: true
  # ```
  class GuardClause < Base
    include AST::Util

    properties do
      since_version "1.0.0"
      enabled false
      description "Check for conditionals that can be replaced with guard clauses"
    end

    MSG = "Use a guard clause (`%s`) instead of wrapping the " \
          "code inside a conditional expression"

    def test(source)
      AST::NodeVisitor.new self, source, skip: [
        Crystal::Assign,
      ]
    end

    def test(source, node : Crystal::Def)
      final_expression =
        if (body = node.body).is_a?(Crystal::Expressions)
          body.last
        else
          body
        end

      case final_expression
      when Crystal::If, Crystal::Unless
        check_ending_if(source, final_expression)
      end
    end

    def test(source, node : Crystal::If | Crystal::Unless)
      return if accepted_form?(source, node, ending: false)

      if (code = guard_clause_source(source, node.then)) &&
         report_issue(source, node, code, keyword(node))
        return
      end

      return unless code = guard_clause_source(source, node.else)

      report_issue(source, node, code, opposite_keyword(node))
    end

    private def check_ending_if(source, node)
      return if accepted_form?(source, node, ending: true)

      report_issue(source, node, "return", opposite_keyword(node))
    end

    private def report_issue(source, node, scope_exiting_keyword, conditional_keyword)
      return unless resolved = resolve_condition(node.cond, conditional_keyword)

      cond, conditional_keyword, not_loc = resolved

      return unless keyword_loc = node.location
      return unless cond_code = node_source(cond, source.lines)

      keyword_end_loc = keyword_loc.adjust(column_number: keyword(node).size - 1)

      example = "#{scope_exiting_keyword} #{conditional_keyword} #{cond_code}"
      # TODO: check if example is too long for single line

      if correctable?(source, node, not_loc)
        return unless end_end_loc = node.end_location

        end_loc = end_end_loc.adjust(column_number: {{ 1 - "end".size }})

        issue_for(keyword_loc, keyword_end_loc, MSG % example) do |corrector|
          replacement = "#{scope_exiting_keyword} #{conditional_keyword}"

          corrector.replace(keyword_loc, keyword_end_loc, replacement)
          corrector.remove(not_loc, not_loc) if not_loc
          corrector.remove(end_loc, end_end_loc)
        end
      else
        issue_for(keyword_loc, keyword_end_loc, MSG % example)
      end
    end

    private def correctable?(source, node, not_loc)
      return false unless node.else.is_a?(Crystal::Nop)
      return true unless not_loc

      # Postfix negation (`foo.!`) starts with its receiver
      source.code[source.pos(not_loc)]? == '!'
    end

    private def resolve_condition(cond, conditional_keyword)
      return {cond, conditional_keyword, nil} unless conditional_keyword == "unless"

      case cond
      when Crystal::Not
        return unless not_loc = cond.location

        {cond.exp, "if", not_loc}
      else
        {cond, conditional_keyword, nil} unless negated_condition?(cond)
      end
    end

    private def keyword(node : Crystal::If)
      "if"
    end

    private def keyword(node : Crystal::Unless)
      "unless"
    end

    private def opposite_keyword(node : Crystal::If)
      "unless"
    end

    private def opposite_keyword(node : Crystal::Unless)
      "if"
    end

    private def accepted_form?(source, node, ending)
      return true if node.is_a?(Crystal::If) && node.ternary?
      return true unless cond_loc = node.cond.location
      return true unless cond_loc.same_line?(node.cond.end_location)
      return true unless (then_loc = node.then.location).nil? || cond_loc < then_loc

      if ending
        !node.else.is_a?(Crystal::Nop) ||
          !node.else_location.nil? ||
          flow_command?(node.then, in_loop: false)
      else
        return true if node.else.is_a?(Crystal::Nop)
        return true unless code = node_source(node, source.lines)

        code.starts_with?("elsif")
      end
    end

    private def guard_clause_source(source, node)
      return unless location = node.location

      end_location =
        case node
        when Crystal::Return, Crystal::Break, Crystal::Next
          control_exp_end_location(node, source.lines)
        when Crystal::Call
          node.end_location if raise?(node)
        end

      return unless end_location
      return unless location.same_line?(end_location)

      source_between(location, end_location, source.lines)
    end
  end
end

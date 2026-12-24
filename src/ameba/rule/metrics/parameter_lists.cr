module Ameba::Rule::Metrics
  # A rule that disallows methods with too many parameters. It checks both the total
  # number of parameters and the number of optional parameters.
  #
  # YAML configuration example:
  #
  # ```
  # Metrics/ParameterLists:
  #   Enabled: true
  #   MaxParameters: 4
  #   MaxOptionalParameters: 2
  # ```
  class ParameterLists < Base
    properties do
      since_version "1.8.0"
      description "Disallows methods with a parameter list count higher than `MaxParameters`"
      enabled false
      max_parameters 4
      max_optional_parameters 4
    end

    MSG          = "Parameter count too high [%d/%d]"
    OPTIONAL_MSG = "Optional parameter count too high [%d/%d]"

    def test(source, node : Crystal::Def)
      return if node.args.empty?

      total_parameters = node.args.size
      optional_parameters = node.args.count { |arg| !arg.default_value.nil? }

      if total_parameters > max_parameters
        issue_for(
          node.args.first.location,
          arg_end_location(node.args.last),
          MSG % {total_parameters, max_parameters}
        )
      end

      if optional_parameters > max_optional_parameters
        first_optional_arg = node.args.find! do |arg_node|
          !arg_node.default_value.nil?
        end

        issue_for(
          first_optional_arg.location,
          arg_end_location(node.args.last),
          OPTIONAL_MSG % {optional_parameters, max_optional_parameters}
        )
      end
    end

    private def arg_end_location(arg : Crystal::Arg)
      arg.default_value.try(&.end_location) ||
        arg.restriction.try(&.end_location) ||
        arg.location.try(&.adjust(column_number: arg.name.size - 1))
    end
  end
end

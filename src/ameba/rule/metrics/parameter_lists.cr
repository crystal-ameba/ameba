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
      description "Disallows methods with a parameter list count higher than `MaxParameters` and `MaxOptionalParameters`"
      enabled false
      max_parameters 4
      max_optional_parameters 2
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
          node.args.last.end_location,
          MSG % {total_parameters, max_parameters}
        )
      end

      if optional_parameters > max_optional_parameters
        first_optional_arg = node.args.find! do |arg_node|
          !arg_node.default_value.nil?
        end

        issue_for(
          first_optional_arg.location,
          node.args.last.end_location,
          OPTIONAL_MSG % {optional_parameters, max_optional_parameters}
        )
      end
    end
  end
end

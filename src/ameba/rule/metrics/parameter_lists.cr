module Ameba::Rule::Metrics
  # A rule that disallows methods and proc literals with too many parameters. It checks
  # both the total number of parameters and the number of optional parameters.
  # Named-only parameters can be left out of the total by setting
  # `CountNamedParameters` to `false`. They never count as optional ones.
  #
  # YAML configuration example:
  #
  # ```
  # Metrics/ParameterLists:
  #   Enabled: true
  #   MaxParameters: 5
  #   MaxOptionalParameters: 3
  #   CountNamedParameters: true
  # ```
  class ParameterLists < Base
    properties do
      since_version "1.8.0"
      description "Disallows methods and proc literals with a parameter list count higher than `MaxParameters` and `MaxOptionalParameters`"
      enabled false
      max_parameters 5
      max_optional_parameters 3
      count_named_parameters true
    end

    MSG          = "Parameter count too high [%d/%d]"
    OPTIONAL_MSG = "Optional parameter count too high [%d/%d]"

    def test(source, node : Crystal::Def)
      args = node.args.reject(&.name.empty?)
      double_splat = node.double_splat
      named_args = (index = node.splat_index) ? node.args[(index + 1)..] : [] of Crystal::Arg
      optional_parameters = (args - named_args).select(&.default_value)

      total_parameters = args.size + (double_splat ? 1 : 0)
      total_parameters -= named_args.size unless count_named_parameters?

      start_position, end_position = fetch_positions(node, args, double_splat)

      if total_parameters > max_parameters
        issue_for(
          start_position,
          end_position,
          MSG % {total_parameters, max_parameters}
        )
      end

      if optional_parameters.size > max_optional_parameters
        issue_for(
          optional_parameters.first.location,
          end_position,
          OPTIONAL_MSG % {optional_parameters.size, max_optional_parameters}
        )
      end
    end

    private def fetch_positions(node, args, double_splat)
      first_location = args.first?.try(&.location)
      double_splat_location = double_splat.try(&.location).try(&.adjust(column_number: -2))

      start_position = first_location || double_splat_location
      end_position = double_splat.try(&.end_location) || args.last?.try(&.end_location)

      if node.splat_index == 0 && !node.args.first.name.empty?
        start_position = start_position.try(&.adjust(column_number: -1))
      end

      {start_position, end_position}
    end
  end
end
